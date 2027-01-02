// Public Client acceptance of the GitHub Issue comment Effect on the standard
// installed HTTPS Host, against an independent HTTPS fixture that answers as
// the GitHub GraphQL API. Every expectation (subjects, bodies, comment count)
// is written by hand from the fixture's tables; nothing is derived from
// product output.
import assert from 'node:assert/strict';
import {execFile, execFileSync, fork} from 'node:child_process';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign, verify} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, mkdtemp, readFile, rename, rm, writeFile} from
  'node:fs/promises';
import {createServer} from 'node:https';
import {realpathSync} from 'node:fs';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {DatabaseSync} from 'node:sqlite';
import {basename, dirname, join} from 'node:path';
import test, {after, type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {AddressInfo} from 'node:net';
import {readOriginalModelCalls, readRunSourceCustody} from '../../../../scripts/fixtures/committed-model-settlement.fixture.mjs';
import {nativeJoinedFileInput} from '../../../../scripts/fixtures/native-joined-model-run.mjs';
import {projectListingPolicy} from '../../../../scripts/fixtures/native-file-model-effect-policy.mjs';
import {configureModelTask} from '../../../../scripts/native-cli-model-scenario.mjs';
import {writeAdoptedModelAuthorization} from '../../../../scripts/fixtures/adopted-model-authorization.mjs';
import {configuration as modelConfiguration, expected as expectedModelRows, program as modelProgram} from
  '../../../../scripts/fixtures/installed-infer-fixture.mjs';
import {committedEffectApprovalExit, damageRetainedEffectResult, readCommittedEffectReceipts}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {inspectNamedResultManifest, residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from
  '../../../../scripts/test-native-local-source-result.mjs';
import type {RunReference} from '../../../../packages/sdk/index.mjs';
import type {ColdSavedInput, ColdSavedReceipt, ModelSettlementCommitFault, ModelSettlementCommitReceipt} from './github-comment-saved-child.fixture.mjs';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import {canonicalJson, contentCid} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {prepareCalendarModelSource} from '../../calendar/test/calendar-model-source.fixture.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {assertOneCommentAfterLostReply, githubCommentApprovalLogicalResultCid, githubCommentApprovalRow,
  githubCommentProgram, logicalCommentBody, loseCommentReply,
  openGithubCommentExchange, requireGithubCommentPreview, requireUnresolvedGithubComment, resolveGithubClientPackage,
  type GithubCommentRow} from './github-comment-exchange.fixture.mjs';
import {commentSends, graphqlRoute, issueReads} from './github-graphql.fixture.mjs';
import {githubReadFixtureConnectorId, githubReadFixtureDeclaration, githubSourceFixtureLimits,
  INSTALLED_GITHUB_SOURCE_VERSION, type GitHubEffectPublication as Published} from './github-publication.fixture.mjs';
const {connect, signCheckpointAnswer}: typeof import('@actql/sdk') = await import(resolveGithubClientPackage('@actql/sdk'));
const {connect: connectLocal}: typeof import('@actql/node') = await import(resolveGithubClientPackage('@actql/node'));
const {publishEffect, publishSource}: typeof import('@actql/local-node') = await import(resolveGithubClientPackage('@actql/local-node'));
const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
  await import(resolveGithubClientPackage('@actql/local-node/http-host'));
const observer = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {observeCombinedRunJournal, registerSqliteOpenRecorder, sqliteOpens} = await import(observer.href);
const sqliteRecorder = registerSqliteOpenRecorder();
after(() => sqliteRecorder.deregister());
const INSTALLED_GITHUB_SITE_VERSION = 'actql-installed-github-site/0.1';
const INSTALLED_GITHUB_EFFECT_VERSION = 'actql-installed-github-effect/0.1';

type Client = Awaited<ReturnType<typeof connect>>;
type Execution = Awaited<ReturnType<Client['attach']>>;
type Installation = Awaited<ReturnType<typeof installation>>;
type Host = Awaited<ReturnType<Installation['openHost']>>;
type CommentExchange = Awaited<ReturnType<typeof openGithubCommentExchange>>;
type Api = CommentExchange['api'];
type Faults = Parameters<typeof openGithubCommentExchange>[1];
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

const secret = async () => 'test-only-token';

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
// The retained Model Run and the Effect use one installed Journal. The Model
// seed must perform its own original HTTPS invocation under that same adoption.
async function addRetainedModel(t: TestContext, source: string, artifactDirectory: string,
  runtimeSha256: string, principal: string, connection: string, dataPolicy?: string, modelItems = 1) {
  const provider = 'models/packed', model = 'packed-risk-model';
  const providerToken = 'fixture-model-token';
  const path = '/v1/chat/completions';
  const peer = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: path,
    handle(request) {
      const body = JSON.parse(request.body);
      assert.equal(request.authorized, true);
      assert.equal(body.model, model);
      const user = body.messages.find((message: {role: string}) => message.role === 'user');
      assert.ok(user);
      assert.deepEqual(JSON.parse(user.content), {text: 'urgent'});
      return {body: {id: 'packed-request', object: 'chat.completion', created: 1, model,
        choices: [{index: 0, message: {role: 'assistant', content: '{"reason":null,"risk":"high"}'},
          finish_reason: 'stop'}], usage: {prompt_tokens: 1, completion_tokens: 2, total_tokens: 3}}};
    }}]});
  const environmentPath = join(source, 'environment.json');
  const environment = JSON.parse(await readFile(environmentPath, 'utf8'));
  const {installation} = modelConfiguration(environment);
  const [task] = JSON.parse(installation.environmentWire).model_task_contracts;
  const prompt = {version: 'actql-model-prompt/0.1', payload: {
    format: 'actql.openai_chat_prompt/0.1', instructions: 'Classify urgency.'}};
  const configured = await configureModelTask({project: source, endpoint: peer.origin + path,
    certPath: peer.caPath,
    dataPolicy: dataPolicy ?? await readFile(join(artifactDirectory, 'data', 'result-policy.json'), 'utf8'),
    runtimeSha256, selection: {prefix: 'model', taskId: task.task_id, model, token: providerToken,
      provider, apiMode: 'chat-completions'}, itemCount: modelItems, projectRegistry: false,
    originalTask: {task: {...task, prompt_template_cid: contentCid(prompt), data_handling: {
      ...task.data_handling, allowed_regions: ['explicit-fixture-region']}},
    prompt: {...prompt, self_cid: contentCid(prompt)}}});
  const authorization = await writeAdoptedModelAuthorization(source, principal, connection);
  environment.model_task_contracts = [configured.task];
  Object.assign(environment.host_policy_profile.capacity, {max_model_request_bytes_per_item: 32768,
    max_model_input_tokens_per_item: 256, max_model_total_duration_ms: 6000 * modelItems});
  delete environment.evidence_bundle_cid;
  const environmentCid = contentCid(environment);
  await writeFile(environmentPath, canonicalJson({...environment, evidence_bundle_cid: environmentCid}));
  return {configured, authorization, environmentCid, calls: () => peer.seen().length};
}

// Explain against the same physical Project before adopting the Model policy.
// The preview has its own Host, Account and Store and never submits a Run.
async function prepareProjectListing(root: string, destination: string, artifactDirectory: string,
  artifact: Parameters<typeof writeFiniteValuesOperatorFixture>[0]['artifact']) {
  const directory = join(root, 'preview');
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory, resultName: 'answer'});
  const data = join(root, 'data');
  await mkdir(data, {mode: 0o700});
  await writeFile(join(data, 'urgent'), 'original listing input\n', {mode: 0o600, flag: 'wx'});
  const documents = {
    'actql.config.json': {version: 'actql-config/0.1', connectors: 'connectors.json'},
    'connectors.json': {version: 'actql-connectors/0.1', connections: {
      files: {connector: 'local', root: '../../data', tables: {}, resourceClassifications: {files: 'internal'}},
    }},
  };
  for (const [name, document] of Object.entries(documents)) {
    for (const dir of [source, destination]) {
      await writeFile(join(dir, name), canonicalJson(document), {mode: 0o600, flag: 'wx'});
    }
  }
  const files = Object.keys(documents);
  const access = {...residentSourceFixturePermission('read-project-files', 'files', 'read'),
    connection: {any_of: ['files']}};
  const configPath = join(source, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  config.native.local.installation_files = [...config.native.local.installation_files, ...files].sort();
  await writeFile(configPath, canonicalJson(config));
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  account.entries = [...account.entries, access].sort((a, b) => a.entry_id.localeCompare(b.entry_id));
  await writeFile(accountPath, canonicalJson(account));
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory: source});
  const client = await connectLocal({mode: 'local', durability: 'durable', installation: {directory}});
  try {
    const preview = await client.explain('SELECT path FROM LIST_FILES(files)', {format: 'sql'});
    const [listing, extra] = preview.context.items.filter(item => item.kind === 'source');
    assert(listing && extra === undefined);
    assert.equal(listing.link_state, 'linked');
    assert.equal(listing.source_view.connector, 'files');
    assert.equal(listing.source_view.resource, 'files');
    return {files, access, dataPolicy: projectListingPolicy(listing.source_view.contract_cid),
      changeListing: () => rename(join(data, 'urgent'), join(data, 'changed'))};
  } finally {
    await client.close();
  }
}

const commentReviewerId = 'github-comment-reviewer';
const commentReviewerKey = 'github-comment-key';

async function installation(t: TestContext, {faults = [], commit, existingCombined = false,
  adoptedTransport = 'https', twoMappings = false, reversedProfiles = false, fileInput, issueSource,
  modelSource, valuesModel = false, storeObjects, resultStoreBytes, modelItems = 1, modelApproval = false,
  configuredEffectSigner = false}: {
    faults?: Faults; commit?: string; existingCombined?: boolean;
    twoMappings?: boolean;
    reversedProfiles?: boolean;
    fileInput?: 'rows' | 'model';
    modelSource?: 'project-file' | 'selected-https';
    issueSource?: GithubCommentRow;
    valuesModel?: boolean;
    storeObjects?: number;
    resultStoreBytes?: {total: number; perResult: number};
    modelItems?: number;
    modelApproval?: boolean;
    adoptedTransport?: 'local' | 'https';
    configuredEffectSigner?: boolean} = {}) {
  const {state, api} = await openGithubCommentExchange(t, faults);
  if (issueSource !== undefined) {
    const repository = state.repositories.get('R_hello');
    assert(repository);
    state.repositories = new Map(state.repositories).set('R_hello', {
      ...repository, issues: [{number: 7, id: issueSource.node_id, title: issueSource.comment}],
    });
  }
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
    type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const hostRoot = join(root, 'state');
  const adoptedPrincipal = 'operator', adoptedConnection = 'cli';
  const attestationResource = 'key/initial-host-attestation';
  await initializeAdoptedEffectOperator(t, root);
  const packageEntry = resolveGithubClientPackage('@actql/local-node');
  const artifactDirectory = realpathSync(fileURLToPath(new URL('./_build/local-runtime', packageEntry)));
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  if (process.env.ACTQL_TEST_GITHUB_CONSUMER !== undefined) {
    const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(binary);
    const native = JSON.parse(await readFile(join(dirname(dirname(binary)), 'artifact.json'), 'utf8'));
    assert.equal(native.sourceSha, process.env.ACTQL_TEST_GITHUB_SOURCE_SHA);
    assert.equal(artifact.sourceSha, native.sourceSha);
    assert.equal(artifact.localRuntime.sha256, native.localRuntime.sha256);
  }
  // The combined root retains eight Model evidence objects and the seed Result.
  // Its later GitHub Effect uses the same Store.
  const withModel = existingCombined || fileInput === 'model' || modelSource !== undefined || valuesModel;
  const combined = withModel || twoMappings;
  const objectLimit = storeObjects ?? (combined ? 16 : undefined);
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact,
    directory: hostRoot, configuredHttps: adoptedTransport === 'https', resultName: 'answer',
    ...(objectLimit === undefined ? {} : {storeObjects: objectLimit})});
  if (resultStoreBytes !== undefined) {
    const path = join(source, 'run-installation.json');
    const settings = JSON.parse(await readFile(path, 'utf8'));
    settings.native.run.store_capacity_bytes = resultStoreBytes.total;
    settings.native.run.result_payload_bytes = resultStoreBytes.perResult;
    await writeFile(path, canonicalJson(settings));
  }
  const files = fileInput ? nativeJoinedFileInput() : undefined;
  const filePayload = join(hostRoot, 'source-data.json');
  if (files !== undefined) {
    const [payload] = Object.values(files.payload);
    assert(payload);
    const {accounts, usage} = payload;
    accounts.rows[0]!.id = 'I_7';
    usage.rows[0]!.id = 'I_7';
    if (fileInput === 'model') accounts.rows[0]!.notes = 'urgent';
    await writeFile(filePayload, canonicalJson(files.payload), {mode: 0o600});
    await writeFile(join(source, 'source-installation.json'), canonicalJson({
      version: 'actql-config/0.1', native: {source: {
        kind: 'declared_file', connections: canonicalJson(files.connections),
        catalog: canonicalJson(files.catalog), data_file: filePayload,
      }},
    }), {mode: 0o600});
    const readPath = join(source, 'read-installation.json');
    const read = JSON.parse(await readFile(readPath, 'utf8'));
    const policy = files.effectivePolicy();
    read.native.result_read.data_policy_cids = [contentCid(fileInput === 'model' ? policy : {...policy,
      classification: 'internal', unknown_provenance: false})];
    await writeFile(readPath, canonicalJson(read));
  }
  const project = modelSource === 'project-file'
    ? await prepareProjectListing(root, source, artifactDirectory, artifact) : undefined;
  const calendar = modelSource === 'selected-https' ? await prepareCalendarModelSource(t, root, source) : undefined;
  const modelPolicy = files === undefined ? project?.dataPolicy ?? calendar?.dataPolicy : canonicalJson(files.effectivePolicy());
  const model = withModel
    ? await addRetainedModel(t, source, artifactDirectory, artifact.localRuntime.sha256,
        adoptedPrincipal, adoptedConnection, modelPolicy, modelItems)
    : undefined;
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
  await writeFile(sitePath, canonicalJson(site));
  const connection = `github:${new URL(api.origin).host}/octocat/hello`;
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  const hostConfiguration = configuredEffectSigner ? join(source, 'host.json') : undefined;
  const reviewerFile = 'comment-reviewer.json';
  const signingKeyFile = 'comment-signing-key.json';
  if (hostConfiguration !== undefined) {
    const {privateKey, publicKey} = generateKeyPairSync('ed25519');
    const privateFile = 'comment-reviewer.key.pem';
    const publicFile = 'comment-reviewer.pub.pem';
    const pem = publicKey.export({type: 'spki', format: 'pem'});
    const reviewer = {principal: adoptedPrincipal, connection: adoptedConnection, enabled: true,
      key_id: commentReviewerKey, public_key_pem: pem};
    const checkpointKinds = ['effect_set'];
    const signingResource = 'key/' + commentReviewerKey;
    const declarations = {
      [reviewerFile]: {version: 'actql-config/0.1', native: {
        effect_reviewer: {...reviewer, reviewer_id: commentReviewerId},
      }},
      [signingKeyFile]: {version: 'actql-config/0.1', native: {signing_key: {...reviewer,
        private_key_file: privateFile, checkpoint_kinds: checkpointKinds,
        purpose: 'reviewer_proof', resource: signingResource,
      }}},
      'host.json': {version: 'actql-host/0.1', signers: {
        [commentReviewerId]: {principal: adoptedPrincipal, key_id: commentReviewerKey,
          private_key: './' + privateFile, public_key: './' + publicFile, checkpoint_kinds: checkpointKinds},
      }},
    };
    await Promise.all([
      ...Object.entries(declarations).map(([file, value]) =>
        writeFile(join(source, file), canonicalJson(value), {mode: 0o600, flag: 'wx'})),
      writeFile(join(source, privateFile), privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600, flag: 'wx'}),
      writeFile(join(source, publicFile), pem, {mode: 0o600, flag: 'wx'}),
    ]);
    account.entries.push(residentSourceFixturePermission('comment-reviewer-sign', signingResource, 'sign'));
  }
  const providerAccess = [entry('comment-commit', commit ?? 'delegate', connection, 'issue_comments', 'effect'),
    {...entry('target-read', 'allow', connection, 'issues', 'read'),
      resource: {any_of: ['issue_comments', 'issues']}}];
  const cancel = {...entry('original-run-cancel', 'allow', adoptedConnection, 'run', 'cancel'),
    principal: {any_of: [adoptedPrincipal]}};
  const review = residentSourceFixturePermission('reviewer-run', 'run', 'resolve');
  const attestation = residentSourceFixturePermission('host-attestation', attestationResource, 'sign');
  const issuer = residentSourceFixturePermission('effect-issuer', 'credential/' + site.credentialAuthorityId, 'issue');
  const modelAccess = model === undefined ? [] : [{
    ...entry('retained-model', 'allow', model.configured.task.connector_id,
      model.configured.task.contract_cid, 'infer'),
    principal: {any_of: [adoptedPrincipal]}, operation: {any_of: modelApproval ? ['model_raw_capture'] :
      ['infer', 'model_raw_capture']},
  }, ...(modelApproval ? [{...entry('retained-model-approval', 'delegate', model.configured.task.connector_id,
    model.configured.task.contract_cid, 'infer'), principal: {any_of: [adoptedPrincipal]}}] : []),
  {...entry('retained-model-issuer', 'allow', adoptedConnection, 'credential/' + model.authorization.issuer, 'issue'),
    principal: {any_of: [adoptedPrincipal]}},
  {...entry('retained-model-sign', 'allow', adoptedConnection, 'key/' + model.authorization.hostKey, 'sign'),
    principal: {any_of: [model.authorization.attester]}}];
  const fileAccess = files?.resources.map(resource =>
    entry('read-file-' + resource, 'allow', files.connection, resource, 'read')) ?? (project ? [project.access] : []);
  const sourceAccess = calendar ? [
    {...residentSourceFixturePermission('read-actual-calendar', calendar.resource, 'read'),
      connection: {any_of: [calendar.connection]}},
    residentSourceFixturePermission('capture-calendar', 'row-source-acquired', 'write'),
  ] : issueSource === undefined ? [] : [
    entry('read-original-issue', 'allow', 'github:gh-hello', 'issues', 'read'),
    residentSourceFixturePermission('capture-original-issue', 'row-source-acquired', 'write'),
  ];
  const configuration = canonicalJson({...account, account_id: 'github-comment-host',
    entries: [...account.entries, ...providerAccess, cancel, review, attestation, issuer, ...modelAccess, ...fileAccess,
      ...sourceAccess]
      .sort((left, right) => left.entry_id.localeCompare(right.entry_id))});
  await writeFile(accountPath, configuration, {mode: 0o600});
  await writeFile(join(source, issuerFile), canonicalJson({version: 'actql-config/0.1',
    native: {credential_issuer: {enabled: true, issuer_authority: site.credentialAuthorityId,
      principal: adoptedPrincipal, connection: adoptedConnection, max_uses: 1,
      expires_at: '2099-01-01T00:00:00.000Z'}}}), {mode: 0o600});
  const effectProfilePath = join(source, 'effect-profile.json');
  const publicationPath = join(source, 'github-publication.json');
  const profile = {
    version: INSTALLED_GITHUB_EFFECT_VERSION, siteProfilePath: sitePath,
    publicationPath, connectorId: githubReadFixtureConnectorId, accountConfigurationWire: configuration,
    writes: [{resource: 'issue_comments', sources: [
      {target: 'subject_id', field: files === undefined ? 'node_id' : 'id', null_behavior: 'reject'},
      {target: 'body', field: files === undefined ? 'comment' : 'notes', null_behavior: 'reject'}]}]};
  await writeFile(effectProfilePath, canonicalJson(profile));
  const adoptedAuthorization = {principal: adoptedPrincipal, connection: adoptedConnection,
    realization: issueSource === undefined && !calendar ? 'source-free-values' : 'row-source-acquired'};
  let resolvedEffectCredentials = 0;
  const registeredSecret = async (scope: Readonly<Record<string, unknown>>) => {
    assert.equal(scope.principal, adoptedPrincipal);
    assert.equal(scope.connectorRegistration, 'github');
    assert.equal(scope.resourceOrigin, api.origin);
    assert.equal(scope.namespaceId, site.namespaceId);
    assert.equal(scope.environment, site.environment);
    assert.equal(scope.siteKey, site.siteKey);
    assert.equal(scope.siteGeneration, site.siteGeneration);
    resolvedEffectCredentials++;
    return secret();
  };
  const httpOptions = async (): Promise<InstalledRemoteHostOptions> => {
    const account = await readFile(accountPath);
    return {directory: hostRoot, resolveSourceSecret: secret, resolveEffectSecret: registeredSecret,
      authenticate: header => header === 'Bearer owner-token' ? adoptedPrincipal : undefined,
      authorization: {...adoptedAuthorization, currentAccount: subject => subject === adoptedPrincipal
        ? account : undefined}};
  };
  const openHost = async () => {
    const host = await openInstalledRemoteHttpHost(await httpOptions());
    const server = createServer({key: tlsKey, cert: tlsCertificate},
      host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    let closed = false;
    const close = async () => {
      if (closed) return;
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
      closed = true;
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
  const publish = (effectProfilePath: string) => publishEffect({
    directory: join(root, 'publication-state'), effectProfilePath, resolveEffectSecret: secret,
  }) as Promise<Published>;
  const published = await publish(effectProfilePath);
  const {mappings, ...repositoryPublication} = published;
  assert.deepEqual(JSON.parse(await readFile(publicationPath, 'utf8')), repositoryPublication);
  const configFile = join(source, 'config.json');
  const config = JSON.parse(await readFile(configFile, 'utf8'));
  const originals = {profile_file: basename(effectProfilePath), site_file: basename(sitePath),
    publication_file: basename(publicationPath), issuer_file: issuerFile};
  let otherMapping;
  const selectedFiles = new Set([...Object.values(originals), ...(project?.files ?? [])]);
  if (hostConfiguration !== undefined) {
    config.native.local.reviewer_file = reviewerFile;
    config.native.local.effect_review_readers = [adoptedPrincipal];
    selectedFiles.add(reviewerFile);
    selectedFiles.add(signingKeyFile);
  }
  if (twoMappings) {
    // Two Mapping profiles share the same signed Site, publication, and issuer.
    const documents = {...originals, profile_file: 'other-effect.json'};
    const otherProfilePath = join(source, documents.profile_file);
    const writes = profile.writes.map(write => ({...write, sources: write.sources.map(field =>
      field.target === 'body' ? {...field, field: 'feedback'} : field)}));
    await writeFile(otherProfilePath, canonicalJson({...profile, writes}));
    const otherPublication = await publish(otherProfilePath);
    [otherMapping] = otherPublication.mappings;
    for (const file of Object.values(documents)) selectedFiles.add(file);
    config.native.local.effect_http_installation = reversedProfiles ? [documents, originals] : [originals, documents];
  } else {
    config.native.local.effect_http_installation = originals;
  }
  if (files !== undefined) {
    config.native.local.source_file = 'source-installation.json';
    selectedFiles.add('source-installation.json');
  }
  if (issueSource !== undefined) {
    const sourcePublication = 'github-source-publication.json';
    const sourceProfilePath = join(root, 'source-profile.json');
    const sourceProfile = {version: INSTALLED_GITHUB_SOURCE_VERSION, connectorId: profile.connectorId,
      siteProfilePath: sitePath, publicationPath: join(source, sourcePublication),
      accountConfigurationWire: configuration, limits: githubSourceFixtureLimits()};
    await writeFile(sourceProfilePath, canonicalJson(sourceProfile));
    const output = await publishSource({directory: join(root, 'source-publication-state'),
      sourceProfilePath, resolveSourceSecret: secret});
    const declared = await githubReadFixtureDeclaration();
    assert(output !== null && typeof output === 'object' && 'catalogCid' in output);
    assert.equal(output.catalogCid, declared.catalog_cid);
    assert.deepEqual(JSON.parse(await readFile(sourceProfile.publicationPath, 'utf8')), output);
    const environmentPath = join(source, 'environment.json');
    const environment = declaredSourceFixtureEnvironment(await readFile(environmentPath, 'utf8'), declared);
    await writeFile(environmentPath, environment.wire);
    config.native.check_environment.evidence_bundle_cid = environment.evidenceCid;
    config.native.local.source_file = 'config.json';
    config.native.source = {kind: 'https_site', site_file: basename(sitePath), profile_wire: JSON.stringify(sourceProfile)};
    selectedFiles.add(sourcePublication);
  }
  if (calendar) {
    selectedFiles.add(calendar.siteFile);
    config.native.local.source_file = 'config.json';
    config.native.source = {kind: 'https_site', site_file: calendar.siteFile, profile_wire: JSON.stringify(calendar.profile)};
  }
  if (issueSource !== undefined || project || calendar) {
    const readPath = join(source, 'read-installation.json');
    const read = JSON.parse(await readFile(readPath, 'utf8'));
    delete read.native.result_read.data_policy_cids;
    read.native.result_read.accepted_run_policy = true;
    await writeFile(readPath, canonicalJson(read));
  }
  config.native.local.account_id = 'github-comment-host';
  config.native.local.initial_host_signing = {
    principal: adoptedPrincipal, connection: adoptedConnection, resource: attestationResource,
  };
  config.native.local.installation_files = [
    ...config.native.local.installation_files, ...selectedFiles, 'host.json',
    ...(model?.configured.files ?? []), ...(model?.authorization.files ?? []),
  ].sort();
  if (model !== undefined) {
    config.native.check_environment.evidence_bundle_cid = model.environmentCid;
    config.native.local.model_http_installations = [model.configured.installation];
    config.native.local.model_authorization_file = model.authorization.file;
  }
  await writeFile(configFile, canonicalJson(config));
  const observeJournal = existingCombined ? observeCombinedRunJournal(hostRoot) : undefined;
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory: hostRoot,
    configurationDirectory: source, initializeSigning: true, hostConfiguration});
  if (project) await publishSource({directory: hostRoot, projectDirectory: source});
  let original: RunReference | undefined;
  if (model !== undefined && existingCombined) {
    const priorHost = await openHost();
    const client = await priorHost.as('owner-token');
    const execution = await client.run(modelProgram, {submissionRef: client.newSubmission({nonce: 'existing-combined-result'})});
    const saved = await execution.wait();
    assert.equal(saved.status, 'succeeded', JSON.stringify(saved));
    assert.equal(model.calls(), 1);
    assert.deepEqual(await execution.result('answer').all(), expectedModelRows);
    original = execution.ref;
    await client.close();
    await priorHost.close();
  }
  const [mapping] = mappings;
  const openLocal = async () => {
    const client = await connectLocal({mode: 'local', durability: 'durable',
      installation: {directory: hostRoot, resolveEffectSecret: registeredSecret,
        ...(issueSource === undefined ? {} : {resolveSourceSecret: secret})}});
    const close = () => client.close();
    closers.push(close);
    return {as: async () => client, close};
  };
  const coldInput = (ref: RunReference, readResult: boolean, observeOwners = false): ColdSavedInput => ({directory: hostRoot,
    key: tlsKey.toString('utf8'), cert: tlsCertificate.toString('utf8'), ref, readResult, observeOwners,
    adopted: {...adoptedAuthorization, accountPath, transport: adoptedTransport}});
  const coldSaved = (ref: RunReference, readResult: boolean, observeOwners = false) =>
    readColdSaved(coldInput(ref, readResult, observeOwners));
  return {api, state, mapping, otherMapping, hostRoot, hostConfiguration, openHost, httpOptions, openLocal, coldInput, coldSaved, project,
    original, observeJournal, model, calendar, cert: tlsCertificate.toString('utf8'),
    resolvedEffectCredentials: () => resolvedEffectCredentials,
    program: (rows: readonly GithubCommentRow[], options?: Parameters<typeof githubCommentProgram>[2]) =>
      githubCommentProgram(mapping, rows, options)};
}

function forkEffectFixture(timeout = 20_000) {
  return fork(fileURLToPath(new URL('./github-comment-saved-child.fixture.mjs',
    import.meta.url)), [], {execArgv: [], timeout,
    stdio: ['ignore', 'inherit', 'inherit', 'ipc']});
}

async function readColdSaved(input: ColdSavedInput, timeout?: number) {
  const child = forkEffectFixture(timeout);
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
const execFileAsync = promisify(execFile);

// Submit and wait until the Run is held for approval or has ended.
async function submitted(setup: Pick<Installation, 'program'>, host: Host, requestId: string,
  rows: readonly GithubCommentRow[],
  options?: Parameters<Installation['program']>[1]) {
  const client = await host.as('owner-token');
  const submissionRef = client.newSubmission({nonce: requestId});
  const execution = await client.run(setup.program(rows, options), {format: 'json',
    submissionRef});
  const state = await waitFor(async () => {
    const current = await execution.status();
    return current.status === 'waiting_checkpoint' ||
      terminal.includes(current.status) ? current : undefined;
  });
  return {execution, state, submissionRef};
}

async function approve(setup: Installation, host: Host, execution: Execution, expected?: CommentPreview) {
  const reviewer = await host.as('owner-token');
  const original = await reviewer.attach(execution.ref);
  const preview = requireGithubCommentPreview(await original.status());
  if (expected !== undefined) assert.deepEqual(preview, expected);
  assert.equal(commentSends(setup.api).length, 0);
  await resolveAdoptedComment(setup, host, execution, preview, 'https', 'approved');
  return original;
}

async function stopAtEffectCommit(setup: Installation, execution: Execution, preview: CommentPreview,
    receiptLeaseMark?: string) {
  assert.deepEqual(commentSends(setup.api), []);
  const child = forkEffectFixture();
  const closed = once(child, 'close');
  let reviewer: Client | undefined;
  try {
    const listening = Promise.race([
      once(child, 'message').then(([message]) => message as {endpoint: string}),
      closed.then(exit => {throw new Error(`Approval Host stopped before listening: ${exit}`);}),
    ]);
    child.send({...setup.coldInput(execution.ref, false), stopAtApproval: receiptLeaseMark === undefined,
      receiptLeaseMark});
    const {endpoint} = await listening;
    reviewer = await connect({mode: 'remote', endpoint, token: 'owner-token', durability: 'durable'});
    const attached = await reviewer.attach(execution.ref);
    if (receiptLeaseMark === undefined) {
      assert.deepEqual(requireGithubCommentPreview(await attached.status()), preview);
      const active = reviewer;
      await assert.rejects(resolveAdoptedComment(setup, {as: async () => active}, execution, preview,
        'https', 'approved'), {code: 'ResolutionUnknown'});
    } else {
      const resume = Promise.allSettled([attached.reconcile({signal: AbortSignal.timeout(15_000)})]);
      await Promise.all([closed, resume]);
    }
    assert.deepEqual(await closed, [committedEffectApprovalExit, null]);
    if (receiptLeaseMark === undefined) assert.deepEqual(commentSends(setup.api), []);
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
    await reviewer?.close();
  }
}

async function appliedCommentState(setup: Installation, original: Execution) {
  await waitFor(() => confirmationReads(setup.api).length === 1);
  return waitFor(async () => {
    const current = await original.status();
    return terminal.includes(current.status) ? current : undefined;
  });
}

const subjectChecks = (api: Api) => api.seen()
  .filter(entry => entry.pathname === '/graphql')
  .map(entry => JSON.parse(entry.body) as Recorded)
  .filter(request => request.query.startsWith('query ActqlCommentSubject('));

const confirmationReads = (api: Api) => api.seen().filter(entry => entry.pathname === '/graphql')
  .map(entry => JSON.parse(entry.body) as Recorded)
  .filter(request => request.query.startsWith('query ActqlConfirmComment('));

async function resolveAdoptedComment(setup: Installation, reopened: Pick<Host, 'as'>, execution: Execution,
  preview: CommentPreview, transport: 'local' | 'https', decision: 'approved' | 'rejected') {
  const reviewer = await reopened.as('owner-token');
  const {items} = await reviewer.checkpoints({checkpointId: preview.checkpointId});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint.kind, 'effect_set');
  assert.equal(checkpoint.checkpointId, preview.checkpointId);
  assert.equal(checkpoint.checkpointCid, preview.checkpointCid);
  assert.ok(checkpoint.subject.kind === 'run_unit');
  assert.equal(checkpoint.subject.runId, preview.runId);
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

test('Native CLI approval sends a registered GitHub comment once and a cold SDK reads the same Result', async t => {
  const setup = await installation(t, {adoptedTransport: 'local'});
  const rows = [githubCommentApprovalRow];
  const submitting = await setup.openLocal();
  const {execution, state, submissionRef} = await submitted(setup, submitting, 'cli-approval', rows);
  const preview = requireGithubCommentPreview(state);
  assert.deepEqual(commentSends(setup.api), []);
  await submitting.close();

  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', resolveGithubClientPackage('@actql/local-node')));
  // Keep the existing loopback provider available while the Native CLI runs.
  const approval = execFileAsync(cli, ['--mode', 'local', '--config-root', join(setup.hostRoot, 'source'),
    '--config-file', 'config.json', 'approve', preview.checkpointId, '--wait', '--json'], {
    cwd: setup.hostRoot, encoding: 'utf8', timeout: 15_000,
    env: {...process.env, ACTQL_TEST_GITHUB_TOKEN: await secret(),
      ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(artifactDirectory)},
  });
  const completedByCli = JSON.parse((await approval).stdout) as {run_id: string; status: string};
  assert.equal(completedByCli.run_id, preview.runId);
  assert.equal(completedByCli.status, 'succeeded');
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', rows[0].comment]]);
  assert.equal(setup.state.comments.length, 1);

  const requests = setup.api.seen().length;
  const reading = await setup.openLocal();
  const client = await reading.as();
  const original = await client.attach(execution.ref);
  const completed = await original.status();
  assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
  assert.equal(completed.run_id, preview.runId);
  assert.equal(completed.result_available, true);
  const result = original.result('answer');
  const expectedResult = await result.describe();
  assert.deepEqual(await result.all(), rows);
  await reading.close();

  const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
  const manifest = inspectNamedResultManifest(journal, execution.ref.runDefinitionCid);
  const artifact = manifest.results.answer;
  assert.ok(artifact);
  assert.equal(artifact.result_artifact_cid, expectedResult.resultArtifactCid);
  assert.equal(artifact.logical_result_cid, githubCommentApprovalLogicalResultCid);
  const saved = await readColdSaved({...setup.coldInput(execution.ref, true), submissionRef, expectedResult});
  assert.notEqual(saved.pid, process.pid);
  assert.notEqual(saved.pid, approval.child.pid);
  assert.equal(saved.runId, preview.runId);
  assert.equal(saved.status, 'succeeded');
  assert.equal(saved.resultAvailable, true);
  assert.deepEqual(saved.rows, rows);
  assert.deepEqual(inspectNamedResultManifest(journal, execution.ref.runDefinitionCid), manifest);
  assert.equal(setup.api.seen().length, requests);
  t.diagnostic(JSON.stringify({sdkPid: process.pid, cliPid: approval.child.pid, coldSdkPid: saved.pid,
    runId: saved.runId, resultArtifactCid: expectedResult.resultArtifactCid,
    resultSchemaCid: expectedResult.resultSchemaCid, logicalResultCid: artifact.logical_result_cid,
    programSha256: createHash('sha256').update(setup.program(rows)).digest('hex'),
    comments: setup.state.comments.length, additionalProviderRequests: setup.api.seen().length - requests}));
});

async function prepareNativeCommentSubmission(setup: Installation, requestId: string,
  rows: readonly GithubCommentRow[], document = setup.program(rows), expectVerified = true) {
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', resolveGithubClientPackage('@actql/local-node')));
  const source = join(setup.hostRoot, 'source');
  const options = {cwd: setup.hostRoot, encoding: 'utf8' as const, timeout: 15_000,
    env: {...process.env, ACTQL_TEST_GITHUB_TOKEN: await secret(),
      ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(artifactDirectory)}};
  const native = (...args: string[]) => execFileAsync(cli, [
    '--mode', 'local', '--config-root', source, '--config-file', 'config.json',
    ...(setup.hostConfiguration === undefined ? [] : ['--host-config', setup.hostConfiguration]),
    '--input-root', setup.hostRoot, ...args,
  ], options);
  const issued = await native('new-submission', '--request-id', requestId);
  const plan = join(setup.hostRoot, 'native-comment.json');
  const reference = join(setup.hostRoot, 'native-submission.json');
  await writeFile(plan, document, {flag: 'wx'});
  await writeFile(reference, issued.stdout, {flag: 'wx'});
  const checked = JSON.parse((await native('check', basename(plan), '--format', 'aql-json', '--json')).stdout);
  if (expectVerified) assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.equal(subjectChecks(setup.api).length, 0);
  const submissionFile = basename(reference);
  const submit = () => native('run', '--program-file', basename(plan), '--format', 'aql-json', '--json',
    '--submission-ref-file', submissionFile, '--request-id', requestId, '--operation-attempt-id', requestId);
  return {native, submit, checked, submissionFile, submissionRef: JSON.parse(issued.stdout) as ReturnType<Client['newSubmission']>};
}

test('Native CLI approval uses the explicitly named registered GitHub Effect reviewer', async t => {
  const setup = await installation(t, {adoptedTransport: 'local', configuredEffectSigner: true});
  const rows = [githubCommentApprovalRow];
  const {native, submit, submissionFile, submissionRef} = await prepareNativeCommentSubmission(
    setup, 'named-effect-reviewer', rows);
  const producer = submit();
  const submitted = JSON.parse((await producer).stdout);
  const preview = requireGithubCommentPreview(submitted.state ?? submitted);
  const lookup = () => native('lookup-submission', '--submission-ref-file', submissionFile);
  const accepted = JSON.parse((await lookup()).stdout);
  assert.equal(accepted.phase, 'ready');
  assert.deepEqual(accepted.submissionRef, submissionRef);
  const refFile = 'named-effect-run.json';
  await writeFile(join(setup.hostRoot, refFile), canonicalJson(accepted.ref), {flag: 'wx'});
  const references = ['--ref-file', refFile, '--submission-ref-file', submissionFile];
  const status = () => native('status', ...references, '--json');
  const readReviewerGrants = () => {
    const journal = new DatabaseSync(join(setup.hostRoot, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      return journal.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_local_grant_originals'
        ORDER BY record_key`).all().map(({body}) => JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')))
        .filter(original => original.signing_purpose === 'reviewer_proof')
        .map(original => JSON.parse(original.grant));
    } finally {
      journal.close();
    }
  };
  const requestsBeforeApproval = [...setup.api.seen()];
  assert.deepEqual(commentSends(setup.api), []);
  await assert.rejects(native('approve', preview.checkpointId, '--signer', 'unregistered-comment-reviewer'),
    (error: {stderr?: string}) => {
      assert.match(error.stderr ?? '', /LocalConfiguredCheckpointSignerUnavailable/u);
      return true;
    });
  assert.deepEqual(readReviewerGrants(), []);
  assert.deepEqual(requireGithubCommentPreview(JSON.parse((await status()).stdout).state), preview);
  assert.deepEqual(setup.api.seen(), requestsBeforeApproval);

  const approval = native('approve', preview.checkpointId, '--signer', commentReviewerId, '--wait', '--json');
  const completed = JSON.parse((await approval).stdout);
  assert.equal(completed.run_id, preview.runId);
  assert.equal(completed.status, 'succeeded');
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', rows[0].comment]]);
  const originalGrants = readReviewerGrants();
  assert.equal(originalGrants.length, 2);
  for (const grant of originalGrants) {
    assert.equal(grant.key_id, commentReviewerKey);
    assert.equal(grant.checkpoint_kind, 'effect_set');
    assert.equal(grant.checkpoint_cid, preview.checkpointCid);
  }
  const requests = [...setup.api.seen()];
  const cold = native('status', preview.runId, '--json');
  const observed = JSON.parse((await cold).stdout);
  assert.equal(new Set([producer.child.pid, approval.child.pid, cold.child.pid]).size, 3);
  assert.equal(observed.run_id, preview.runId);
  assert.equal(observed.status, 'succeeded');
  assert.equal(observed.result_available, true);
  assert.deepEqual(JSON.parse((await lookup()).stdout).ref, accepted.ref);
  const {stdout} = await native('read', ...references, '--result-name', 'answer', '--purpose', 'inspection',
    '--format', 'jsonl', '--attempt-id', 'named-effect-reviewer-read', '--max-output-bytes', '65536');
  assert.deepEqual(stdout.trim().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(setup.api.seen(), requests);
  assert.deepEqual(readReviewerGrants(), originalGrants);
  assert.equal(observed.control?.physical_stop, 'confirmed');
  assert.equal(completed.control?.physical_stop, 'confirmed');
});

for (const entry of ['cli', 'sdk'] as const) {
  test(`an installed ${entry.toUpperCase()} rejects an unavailable write profile during Check and before sending`, async t => {
    const setup = await installation(t, {adoptedTransport: 'local'});
    const document = JSON.parse(setup.program([githubCommentApprovalRow]));
    const stage = document.stages[0];
    const values = stage.steps[0].values;
    values.schema.scratch = {type: 'string', nullable: false};
    values.rows[0].scratch = 'unused';
    stage.steps.push(entry === 'cli' ?
      {from: 'selected', drop: ['scratch'], as: 'write_input'} :
      {from: 'selected', rename: {scratch: 'unused'}, as: 'write_input'});
    stage.results.rows.from = 'write_input';
    const wire = JSON.stringify(document);
    const requests = [...setup.api.seen()];

    if (entry === 'cli') {
      const {native, submit, checked, submissionFile, submissionRef} =
        await prepareNativeCommentSubmission(setup, 'unavailable-write-cli',
          [githubCommentApprovalRow], wire, false);
      assert.deepEqual(checked.report.runnable,
        {verdict: 'no', reasons: [{code: 'implementation_limit'}]});
      await assert.rejects(submit(), {code: 1});
      const saved = JSON.parse((await native('lookup-submission', '--submission-ref-file', submissionFile)).stdout);
      assert.equal(saved.phase, 'preparation_failed');
      assert.deepEqual(saved.submissionRef, submissionRef);
      assert.equal(saved.problem.classification, 'implementation_limit');
      assert.equal(saved.ref, undefined);
    } else {
      const host = await setup.openLocal();
      try {
        const client = await host.as();
        const checked = await client.check(document, {kind: 'program', scope: 'bound_input'});
        assert.equal(checked.outcome, 'completed', JSON.stringify(checked));
        assert.deepEqual(checked.report.runnable,
          {verdict: 'no', reasons: [{code: 'implementation_limit'}]});
        const submissionRef = client.newSubmission({nonce: 'unavailable-write-sdk'});
        await assert.rejects(client.run(wire, {format: 'json', submissionRef}),
          {code: 'SubmissionPreparationFailed'});
        const saved = await client.lookupSubmission(submissionRef);
        assert.equal(saved.kind, 'preparation_failed');
        assert.deepEqual(saved.submissionRef, submissionRef);
        assert.equal(saved.problem.classification, 'implementation_limit');
      } finally {
        await host.close();
      }
    }
    assert.deepEqual(setup.api.seen(), requests);
  });
}

test('Native CLI submits a registered GitHub comment for SDK approval and cold recovery', async t => {
  const setup = await installation(t, {adoptedTransport: 'local'});
  const rows = [{node_id: 'I_7', comment: 'submitted by the Native CLI'}];
  const {native, submit, submissionFile, submissionRef} =
    await prepareNativeCommentSubmission(setup, 'native-comment', rows);
  const producer = submit();
  await producer;
  const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', submissionFile)).stdout);
  assert(lookup.ref);
  assert.equal(subjectChecks(setup.api).length, 1);
  assert.deepEqual(commentSends(setup.api), []);

  const host = await setup.openLocal();
  const client = await host.as();
  const original = await client.attach(lookup.ref);
  const preview = requireGithubCommentPreview(await original.status());
  await resolveAdoptedComment(setup, host, original, preview, 'local', 'approved');
  const completed = await original.wait({until: 'terminal', signal: AbortSignal.timeout(10_000)});
  assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
  assert.equal(completed.run_id, preview.runId);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', rows[0].comment]]);
  const result = original.result('answer');
  const expectedResult = await result.describe();
  assert.deepEqual(await result.all(), rows);
  await host.close();

  const sends = setup.api.seen().length;
  const saved = await readColdSaved({...setup.coldInput(original.ref, true),
    submissionRef, expectedResult});
  assert.notEqual(saved.pid, producer.child.pid);
  assert.notEqual(saved.pid, process.pid);
  assert.equal(saved.runId, preview.runId);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(saved.rows, rows);
  assert.equal(setup.api.seen().length, sends);
});

for (const [adoptedTransport, reversedProfiles] of [['local', false], ['https', false], ['https', true]] as const) {
  const order = reversedProfiles ? ' with reversed profile order' : '';
  test(`each adopted GitHub Mapping prepares and resumes its own Run over ${adoptedTransport}${order}`, async t => {
    const setup = await installation(t, {adoptedTransport, twoMappings: true, reversedProfiles});
    assert.ok(setup.otherMapping);
    assert.notEqual(setup.mapping.mappingRef, setup.otherMapping.mappingRef);
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    for (const [index, mapping] of [setup.mapping, setup.otherMapping].entries()) {
      const rows = [{node_id: 'I_7', comment: `mapped comment ${index}`}];
      const host = await open();
      const commentField = index === 0 ? 'comment' : 'feedback';
      const program = githubCommentProgram(mapping, rows, {commentField});
      const client = await host.as('owner-token');
      const requestsBeforeCheck = setup.api.seen().length;
      const checked = await client.check(JSON.parse(program), {kind: 'program', scope: 'bound_input'});
      assert.equal(checked.outcome, 'completed', JSON.stringify(checked));
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
      assert.equal(setup.api.seen().length, requestsBeforeCheck);
      const {execution, state} = await submitted({program: () => program}, host, `mapping-${index}`, rows);
      const preview = requireGithubCommentPreview(state);
      assert.equal(commentSends(setup.api).length, index);
      await host.close();
      const requests = setup.api.seen().length;
      const saved = await setup.coldSaved(execution.ref, false);
      assert.equal(saved.runId, preview.runId);
      assert.equal(saved.status, 'waiting_checkpoint');
      assert.equal(setup.api.seen().length, requests);
      const resumed = await open();
      const sameRun = await (await resumed.as('owner-token')).attach(execution.ref);
      assert.deepEqual(requireGithubCommentPreview(await sameRun.status()), preview);
      await resolveAdoptedComment(setup, resumed, sameRun, preview, adoptedTransport, 'approved');
      const done = await sameRun.wait({until: 'terminal', signal: AbortSignal.timeout(10_000)});
      assert.equal(done.status, 'succeeded', JSON.stringify(done));
      assert.equal(done.run_id, preview.runId);
      assert.deepEqual(commentSends(setup.api).slice(index).map(({variables}) =>
        [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', rows[0].comment]]);
      await resumed.close();

      const completedRequests = setup.api.seen().length;
      const completed = await setup.coldSaved(execution.ref, true);
      assert.equal(completed.runId, preview.runId);
      assert.equal(completed.status, 'succeeded');
      assert.deepEqual(completed.rows, [{node_id: 'I_7', [commentField]: rows[0].comment}]);
      assert.equal(setup.api.seen().length, completedRequests);
    }
    if (reversedProfiles) {
      const rows = [{node_id: 'I_7', comment: 'cancelled before dispatch'}];
      const host = await open();
      const program = githubCommentProgram(setup.otherMapping, rows, {commentField: 'feedback'});
      const {execution, state, submissionRef} = await submitted({program: () => program}, host, 'cancel-reversed-mapping', rows);
      const preview = requireGithubCommentPreview(state);
      const requests = setup.api.seen().length;
      const sends = commentSends(setup.api).length;
      await resolveAdoptedComment(setup, host, execution, preview, adoptedTransport, 'rejected');
      await host.close();
      const saved = await readColdSaved({...setup.coldInput(execution.ref, false), submissionRef});
      assert.notEqual(saved.pid, process.pid);
      assert.equal(saved.runId, preview.runId);
      assert.equal(saved.status, 'cancelled');
      assert.equal(saved.resultAvailable, false);
      assert.equal(commentSends(setup.api).length, sends);
      assert.equal(setup.api.seen().length, requests);
    }
  });
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`a registered GitHub CREATE retains one approval checkpoint over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const host = await open();
    const {execution, state} = await submitted(setup, host, 'adopted-waiting',
      [{node_id: 'I_7', comment: 'ready to review'}]);
    const preview = requireGithubCommentPreview(state);
    assert.equal(subjectChecks(setup.api).length, 1);
    assert.equal(setup.resolvedEffectCredentials(), 1);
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
    const setup = await installation(t, {adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const host = await open();
    const rows = [{node_id: 'I_7', comment: 'approved after reopening'}];
    const {execution, state} = await submitted(setup, host, 'adopted-approve', rows);
    const preview = requireGithubCommentPreview(state);
    await host.close();

    if (adoptedTransport === 'https') await stopAtEffectCommit(setup, execution, preview);
    const reopened = await open();
    const original = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.deepEqual(original.ref, execution.ref);
    if (adoptedTransport === 'local') {
      assert.deepEqual(requireGithubCommentPreview(await original.status()), preview);
      await resolveAdoptedComment(setup, reopened, execution, preview, adoptedTransport, 'approved');
    } else {
      await original.reconcile();
    }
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
    assert.equal(setup.resolvedEffectCredentials(), 4);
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
    const setup = await installation(t, {adoptedTransport});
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
    const setup = await installation(t, {adoptedTransport, faults: [loseCommentReply]});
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

test('adopted GitHub CREATE retains its first receipt when the next Issue moves', async t => {
  const setup = await installation(t);
  setup.state.subjects.set('I_9', {type: 'Issue', repository: 'R_hello', number: 9});
  const first = await setup.openHost();
  const {execution, state} = await submitted(setup, first, 'partial-comment-moved', [
    {node_id: 'I_7', comment: 'first comment'}, {node_id: 'I_9', comment: 'second comment'},
  ]);
  const preview = requireGithubCommentPreview(state);
  assert.equal(subjectChecks(setup.api).length, 2);
  await first.close();

  const leaseMark = join(setup.hostRoot, 'comment-receipt.lease-expiry');
  await stopAtEffectCommit(setup, execution, preview);
  await stopAtEffectCommit(setup, execution, preview, leaseMark);
  const receipts = () => readCommittedEffectReceipts(setup.hostRoot, execution.ref.runDefinitionCid);
  const prior = receipts();
  assert.equal(prior.length, 1);
  const applied = commentSends(setup.api).map(({variables}) => variables.subjectId);
  assert.equal(applied.length, 1);
  assert.ok(applied[0] === 'I_7' || applied[0] === 'I_9');
  const remaining = applied[0] === 'I_7' ? 'I_9' : 'I_7';
  const issue = setup.state.subjects.get(remaining);
  assert.ok(issue);
  setup.state.subjects.set(remaining, {...issue, repository: 'R_other'});
  const checkedBefore = subjectChecks(setup.api).length;

  const expiry = Number(await readFile(leaseMark, 'utf8'));
  assert.ok(Number.isSafeInteger(expiry) && expiry > 0);
  t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
  const recovery = await setup.openHost();
  const recoveredClient = await recovery.as('owner-token');
  const recovered = await recoveredClient.attach(execution.ref);
  const failed = await recovered.reconcile({signal: AbortSignal.timeout(15_000)});
  assert.equal(failed.run_id, preview.runId);
  assert.equal(failed.status, 'failed', JSON.stringify(failed));
  assert.equal(failed.control?.physical_stop, 'confirmed');
  await assert.rejects(recovered.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  await recoveredClient.close();
  await recovery.close();
  assert.deepEqual(commentSends(setup.api).map(({variables}) => variables.subjectId), applied);
  assert.deepEqual(subjectChecks(setup.api).slice(checkedBefore).map(({variables}) => variables.id), [remaining]);
  assert.deepEqual(receipts(), prior);

  const calls = setup.api.seen().length;
  const saved = await readColdSaved({...setup.coldInput(execution.ref, false), expectedState: failed});
  assert.notEqual(saved.pid, process.pid);
  assert.equal(saved.runId, preview.runId);
  assert.equal(saved.status, 'failed');
  assert.equal(saved.resultAvailable, false);
  assert.equal(setup.api.seen().length, calls);
  assert.deepEqual(receipts(), prior);
});

async function assertAppliedCommentHistory(setup: Installation, saved: ColdSavedReceipt, ref: RunReference) {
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
  const key = createPublicKey(await readFile(join(setup.hostRoot, 'state', 'local-signing-key.pem')));
  assert.equal(verify(null, preimage, key,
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

function assertModelStoreCapacityFailure(state: Awaited<ReturnType<Execution['status']>>) {
  assert.equal(state.status, 'failed');
  assert.equal(state.control?.physical_stop, 'confirmed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_UNPUBLISHED_RUN',
    message: 'Result publication exceeded the Store capacity.'});
}

function readCommentSourceCapacity(directory: string, runDefinitionCid: string) {
  const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const sources = readRunSourceCustody(db, runDefinitionCid);
    assert.deepEqual(sources.map(source => source.slot), [0, 1]);
    const usage = db.prepare(`SELECT COALESCE(sum(reserved_objects), 0) AS objects
      FROM actql_capacity WHERE namespace IN
      ('publication_payload', 'model_evidence_custody', 'client_local_read_evidence')`).get();
    return {sources, objects: usage?.objects};
  } finally {db.close();}
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`a settled Model keeps the original Store capacity failure over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {valuesModel: true, adoptedTransport, storeObjects: 8});
    const host = adoptedTransport === 'local' ? await setup.openLocal() : await setup.openHost();
    const client = await host.as('owner-token');
    const submissionRef = client.newSubmission({nonce: 'original-model-store-capacity'});
    const execution = await client.run(modelProgram, {submissionRef, signal: AbortSignal.timeout(15_000)});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assertModelStoreCapacityFailure(state);
    await assert.rejects(execution.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.equal(setup.model?.calls(), 1);
    await host.close();

    const cold = await readColdSaved({...setup.coldInput(execution.ref, false), submissionRef, expectedState: state});
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, state.run_id);
    assert.equal(setup.model?.calls(), 1);
    assert.deepEqual(commentSends(setup.api), []);
  });
}

function twoModelItemsProgram() {
  const [stage] = modelProgram.stages;
  const [seed, unique, , ...work] = stage.steps;
  assert.ok(seed?.values);
  return {...modelProgram, stages: [{...stage, steps: [
    {...seed, values: {...seed.values, rows: [...seed.values.rows, {id: 'b', text: 'urgent'}]}},
    unique, ...work,
  ]}]};
}

for (const [kind, storeObjects, modelItems, adoptedTransport] of [
  ['evidence', 4, 1, 'local'], ['second', 12, 2, 'https'],
] as const) {
  test(`confirmed Model capacity preserves the ${kind} original over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {valuesModel: true, adoptedTransport, storeObjects, modelItems});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const client = await host.as('owner-token');
    const submissionRef = client.newSubmission({nonce: `confirmed-model-capacity-${kind}`});
    const program = kind === 'second' ? twoModelItemsProgram() : modelProgram;
    const execution = await client.run(program, {submissionRef, signal: AbortSignal.timeout(15_000)});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assertModelStoreCapacityFailure(state);
    await assert.rejects(execution.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
    const originals = readOriginalModelCalls(journal, execution.ref.runDefinitionCid, modelItems, kind !== 'second');
    assert.deepEqual(originals.calls.map(call => call.kind), kind === 'second' ? ['saved', 'unknown'] : ['unknown']);
    assert.equal(originals.runId, state.run_id);
    assert.equal(setup.model?.calls(), modelItems);
    await host.close();
    const cold = await readColdSaved({...setup.coldInput(execution.ref, false), submissionRef, expectedState: state});
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, state.run_id);
    assert.equal(setup.model?.calls(), modelItems);
    assert.deepEqual(readOriginalModelCalls(journal, execution.ref.runDefinitionCid, modelItems, kind !== 'second'), originals);
    assert.deepEqual(commentSends(setup.api), []);
  });
}

function fileModelCapacityProgram() {
  const {source} = nativeJoinedFileInput();
  return {version: 'actql/0.1', id: 'file-model-store-capacity', stages: [
    {id: 'accounts', inputs: {source: source.inputs.account},
      steps: [{select: ['id', 'notes'], as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id', 'notes']}}},
    {id: 'usage', inputs: {source: source.inputs.usage},
      steps: [{select: ['id', 'active_users', 'trend'], as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id', 'active_users', 'trend']}}},
    {id: 'model', inputs: {account: {result: {stage: 'accounts', result: 'rows'}},
      usage: {result: {stage: 'usage', result: 'rows'}}},
      steps: [source.steps[0], {from: 'joined', assert_rows: {unique_by: ['id']}, as: 'unique'},
        {infer: {contract: 'model-task:packed-risk.v1', key: 'id', input: {text: {field: 'notes'}}},
          as: 'inferred'}, {select: ['id', 'outcome'], as: 'answer'}],
      results: {rows: {from: 'answer', fields: ['id', 'outcome']}}},
  ], results: {answer: {from: {stage: 'model', result: 'rows'}}}};
}

test('confirmed Model capacity preserves the file original over local', async t => {
  const setup = await installation(t, {adoptedTransport: 'local', storeObjects: 4, fileInput: 'model'});
  const host = await setup.openLocal();
  const client = await host.as();
  const submissionRef = client.newSubmission({nonce: 'confirmed-model-capacity-file'});
  const execution = await client.run(JSON.stringify(fileModelCapacityProgram()),
    {format: 'json', submissionRef, signal: AbortSignal.timeout(45_000)});
  const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
  assertModelStoreCapacityFailure(state);
  await assert.rejects(execution.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
  const originals = readOriginalModelCalls(journal, execution.ref.runDefinitionCid, 1, true);
  assert.equal(originals.runId, state.run_id);
  assert.deepEqual(originals.calls.map(call => call.kind), ['unknown']);
  assert.equal(setup.model?.calls(), 1);
  await host.close();
  const cold = await readColdSaved({...setup.coldInput(execution.ref, false), submissionRef, expectedState: state});
  assert.notEqual(cold.pid, process.pid);
  assert.equal(cold.runId, state.run_id);
  assert.equal(setup.model?.calls(), 1);
  assert.deepEqual(readOriginalModelCalls(journal, execution.ref.runDefinitionCid, 1, true), originals);
  assert.deepEqual(commentSends(setup.api), []);
});

function modelPublicationCounts(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    return {...database.prepare(`SELECT
      count(*) FILTER (WHERE namespace = 'public_index') AS results,
      count(*) FILTER (WHERE namespace = 'publication_payload') AS payloads
      FROM actql_records`).get()};
  } finally {
    database.close();
  }
}

test('a lost Model settlement COMMIT response does not become Store capacity failure', async t => {
  const setup = await installation(t, {valuesModel: true, adoptedTransport: 'local', storeObjects: 17});
  const host = await setup.openLocal();
  const client = await host.as();
  const submissionRef = client.newSubmission({nonce: 'lost-original-model-settlement-commit-response'});
  await host.close();
  const failing = forkEffectFixture(75_000);
  const closed = once(failing, 'close');
  const reply = once(failing, 'message') as Promise<[ModelSettlementCommitReceipt]>;
  const request: ModelSettlementCommitFault = {loseModelSettlementCommit: true, directory: setup.hostRoot,
    cert: setup.cert, submissionRef};
  failing.send(request);
  assert.deepEqual(await closed, [0, null]);
  const [commitment] = await reply;
  assert.equal(commitment.pid, failing.pid);
  const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
  assert.deepEqual(modelPublicationCounts(journal), {results: 0, payloads: 0});
  const originals = readOriginalModelCalls(journal, commitment.runDefinitionCid, 1);
  assert.equal(originals.runId, commitment.runId);
  assert.deepEqual(originals.calls.map(({kind}) => kind), ['saved']);
  const original = originals.calls[0];
  assert.ok(original?.kind === 'saved' && original.attemptCid === commitment.attemptCid);
  assert.equal(setup.model?.calls(), 1);
  const reopened = await setup.openLocal();
  const lookup = await (await reopened.as()).lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.equal(lookup.admission.ref.runDefinitionCid, commitment.runDefinitionCid);
  await reopened.close();
  const cold = await readColdSaved({...setup.coldInput(lookup.admission.ref, true), submissionRef}, 75_000);
  assert.equal(new Set([process.pid, commitment.pid, cold.pid]).size, 3);
  assert.equal(cold.runId, commitment.runId);
  assert.equal(cold.status, 'succeeded');
  assert.equal(cold.resultAvailable, true);
  assert.deepEqual(cold.rows, expectedModelRows);
  assert.deepEqual(modelPublicationCounts(journal), {results: 1, payloads: 1});
  assert.equal(setup.model?.calls(), 1);
  assert.deepEqual(readOriginalModelCalls(journal, commitment.runDefinitionCid, 1), originals);
  assert.deepEqual(commentSends(setup.api), []);
});

function projectModelCapacityProgram() {
  return {version: 'actql/0.1', id: 'project-model-store-capacity', stages: [
    {id: 'model', inputs: {files: {connector: 'files', resource: 'files', view: 'records',
      request: {paths: null, glob: null}}},
    steps: [{select: [{id: 'path'}]}, {assert_rows: {unique_by: ['id']}},
      {infer: {contract: 'model-task:packed-risk.v1', key: 'id', input: {text: {field: 'id'}}}, as: 'answers'}],
    results: {rows: {from: 'answers', fields: ['id', 'outcome', 'value']}}},
  ], results: {answer: {from: {stage: 'model', result: 'rows'}}}};
}

type SignedModelSource = 'source-free' | 'declared-file' | 'project-file' | 'selected-https';

async function signedModelFixture(t: TestContext, source: SignedModelSource,
  adoptedTransport: 'local' | 'https', storeObjects: number) {
  const setup = await installation(t, {
    valuesModel: source === 'source-free', fileInput: source === 'declared-file' ? 'model' : undefined,
    modelSource: source === 'project-file' || source === 'selected-https' ? source : undefined,
    modelApproval: true, adoptedTransport, storeObjects,
  });
  const program = setup.calendar?.program ?? (source === 'project-file' ? projectModelCapacityProgram()
    : source === 'declared-file' ? fileModelCapacityProgram() : modelProgram);
  return {setup, program};
}

for (const [source, storeObjects, expectedSettlement] of [
  ['source-free', 8, false], ['source-free', 11, true], ['declared-file', 13, true], ['project-file', 12, true],
  ['selected-https', 13, true],
] as const) for (const adoptedTransport of ['local', 'https'] as const) {
  const label = source === 'source-free' ? 'signed Model'
    : source === 'selected-https' ? 'a selected HTTPS Site feeds a signed Model'
    : source === 'project-file' ? 'a Project File feeds a signed Model' : 'a declared File feeds a signed Model';
  test(`${label} Store capacity ${storeObjects} over ${adoptedTransport}`, async t => {
    const {setup, program} = await signedModelFixture(t, source, adoptedTransport, storeObjects);
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const host = await open();
    const client = await host.as('owner-token');
    const submissionRef = client.newSubmission({nonce: `signed-model-store-capacity-${storeObjects}`});
    const execution = source === 'source-free'
      ? await client.run(modelProgram, {submissionRef})
      : await client.run(JSON.stringify(program), {format: 'json', submissionRef});
    const waiting = await execution.wait({signal: AbortSignal.timeout(15_000)});
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.ok(waiting.checkpoint);
    assert.equal(setup.model?.calls(), 0);
    if (setup.calendar) assert.equal(setup.calendar.reads(), 1);
    await setup.project?.changeListing();
    const {items} = await client.checkpoints({checkpointId: waiting.checkpoint.id});
    assert.equal(items.length, 1);
    const [checkpoint] = items;
    assert.equal(checkpoint.kind, 'model_invocation');
    const signer = createPrivateKey(await readFile(join(setup.hostRoot, 'source/direct-model-reviewer-key.pem')));
    const modelApproval = await signCheckpointAnswer(checkpoint, 'approved', {
      keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer', sign: bytes => sign(null, bytes, signer),
    });
    await host.close();
    const input = {...setup.coldInput(execution.ref, false), submissionRef};
    const approval = forkEffectFixture(75_000);
    const committed = once(approval, 'close');
    await new Promise<void>((resolve, reject) => approval.send({...input, modelApproval}, error => {
      if (error) reject(error);
      else resolve();
    }));
    assert.deepEqual(await committed, [committedEffectApprovalExit, null]);
    assert.equal(setup.model?.calls(), 0);

    const reopened = await open();
    const resumed = await (await reopened.as('owner-token')).attach(execution.ref);
    const signal = AbortSignal.timeout(60_000);
    const reconciled = await resumed.reconcile({signal});
    const state = await resumed.wait({until: 'terminal', signal});
    assert.equal(state.run_id, waiting.run_id);
    assertModelStoreCapacityFailure(state);
    assert.deepEqual(reconciled, state);
    await assert.rejects(resumed.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
    const originals = readOriginalModelCalls(journal, execution.ref.runDefinitionCid, 1);
    assert.equal(originals.runId, state.run_id);
    assert.deepEqual(originals.calls.map(call => call.kind), [expectedSettlement ? 'saved' : 'unknown']);
    assert.equal(setup.model?.calls(), 1);
    const githubRequests = setup.api.seen().length;
    assert.deepEqual(modelPublicationCounts(journal), {results: 0, payloads: 0});
    await reopened.close();
    const cold = await readColdSaved({...input, expectedState: state}, 75_000);
    assert.equal(new Set([process.pid, approval.pid, cold.pid]).size, 3);
    assert.equal(cold.runId, state.run_id);
    assert.equal(setup.model?.calls(), 1);
    assert.deepEqual(readOriginalModelCalls(journal, execution.ref.runDefinitionCid, 1), originals);
    if (adoptedTransport === 'local' && expectedSettlement) {
      const native = await nativeModelFixtureCommand(setup.hostRoot);
      const refFile = 'signed-capacity-run.json';
      const submissionFile = 'signed-capacity-submission.json';
      await writeFile(join(setup.hostRoot, refFile), JSON.stringify(execution.ref), {flag: 'wx', mode: 0o600});
      await writeFile(join(setup.hostRoot, submissionFile), JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      const status = native('status', '--ref-file', refFile, '--submission-ref-file', submissionFile, '--json');
      const retained = JSON.parse((await status).stdout);
      assert.equal(new Set([process.pid, approval.pid, cold.pid, status.child.pid]).size, 4);
      assert.deepEqual(retained, {kind: 'local_saved_run_state', mode: 'local',
        ref: execution.ref, submissionRef, state, controlRevision: String(state.control?.revision)});
      assert.equal(setup.model?.calls(), 1);
      assert.deepEqual(readOriginalModelCalls(journal, execution.ref.runDefinitionCid, 1), originals);
    }
    assert.deepEqual(modelPublicationCounts(journal), {results: 0, payloads: 0});
    assert.equal(setup.api.seen().length, githubRequests);
    assert.deepEqual(commentSends(setup.api), []);
    if (setup.calendar) assert.equal(setup.calendar.reads(), 1);
    t.diagnostic(JSON.stringify({source, storeObjects, runId: cold.runId, pids: [process.pid, approval.pid, cold.pid],
      sourceReads: setup.calendar?.reads(),
      stop: state.control?.physical_stop, modelSends: setup.model?.calls(), originalCalls: originals.calls.map(call => call.kind)}));
  });
}

async function nativeModelFixtureCommand(hostRoot: string) {
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const runtime = fileURLToPath(new URL('./_build/local-runtime', resolveGithubClientPackage('@actql/local-node')));
  const env = {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
  return (...args: string[]) => execFileAsync(cli, ['--mode', 'local',
    '--config-root', join(hostRoot, 'source'), '--config-file', 'config.json',
    '--input-root', hostRoot, ...args], {cwd: hostRoot, encoding: 'utf8', timeout: 15_000, env});
}

test('Native CLI settlement keeps the original Model Store capacity failure for a cold SDK', async t => {
  const setup = await installation(t, {valuesModel: true, adoptedTransport: 'local', storeObjects: 8});
  const native = await nativeModelFixtureCommand(setup.hostRoot);
  const requestId = 'original-model-store-capacity';
  const referenceFile = 'model-submission.json';
  const programFile = 'model-store-capacity.json';
  const {stdout: referenceWire} = await native('new-submission', '--request-id', requestId);
  const submissionRef: ReturnType<Client['newSubmission']> = JSON.parse(referenceWire);
  await writeFile(join(setup.hostRoot, referenceFile), referenceWire, {flag: 'wx', mode: 0o600});
  await writeFile(join(setup.hostRoot, programFile), JSON.stringify(modelProgram), {flag: 'wx', mode: 0o600});
  const producing = native('run', '--program-file', programFile, '--format', 'aql-json', '--json',
    '--submission-ref-file', referenceFile, '--request-id', requestId, '--operation-attempt-id', requestId);
  const producerExit = await producing.then(() => 0, (error: NodeJS.ErrnoException) => {
    // A Local command may exit on the original publication refusal.
    assert.equal(typeof error.code, 'number');
    return error.code;
  });
  assert.equal(setup.model?.calls(), 1);
  const lookingUp = native('lookup-submission', '--submission-ref-file', referenceFile);
  const lookup: {ref: RunReference; phase: string; history: string; submissionRef: typeof submissionRef} =
    JSON.parse((await lookingUp).stdout);
  assert.equal(lookup.phase, 'ready');
  assert.equal(lookup.history, 'retained');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  const {ref} = lookup;
  assert(ref);
  const runFile = 'model-run.json';
  await writeFile(join(setup.hostRoot, runFile), JSON.stringify(ref), {flag: 'wx', mode: 0o600});
  const checking = native('status', '--ref-file', runFile, '--submission-ref-file', referenceFile, '--json');
  const saved: {ref: RunReference; submissionRef: typeof submissionRef; state: Awaited<ReturnType<Execution['status']>>} =
    JSON.parse((await checking).stdout);
  assert.deepEqual(saved.ref, ref);
  assert.deepEqual(saved.submissionRef, submissionRef);
  const {state} = saved;
  assertModelStoreCapacityFailure(state);
  const cold = await readColdSaved({...setup.coldInput(ref, false), submissionRef, expectedState: state});
  assert.equal(cold.runId, state.run_id);
  assert.equal(new Set([producing.child.pid, lookingUp.child.pid, checking.child.pid, cold.pid]).size, 4);
  assert.equal(setup.model?.calls(), 1);
  assert.deepEqual(commentSends(setup.api), []);
  t.diagnostic(JSON.stringify({producerExit, producerPid: producing.child.pid, statusPid: checking.child.pid,
    coldPid: cold.pid, runId: cold.runId}));
});

test('Native CLI signed source-free Model retains its original Store capacity failure', t =>
  checkNativeSignedModel(t, 'source-free', 11, 'failed'));

// Four original File reservations coexist with nine Model objects. Only a
// fourteenth reservation can admit the named Result after settlement.
test('a declared File feeds a signed Model whose Result exceeds Store capacity over Native CLI', t =>
  checkNativeSignedModel(t, 'declared-file', 13, 'failed'));

test('a declared File feeds a Model resumed by Native CLI with registered declarations', t =>
  checkNativeSignedModel(t, 'declared-file', 14, 'succeeded'));

// One Project listing retains three input objects alongside nine Model objects.
test('a Project File feeds a signed Model whose Result exceeds Store capacity over Native CLI', t =>
  checkNativeSignedModel(t, 'project-file', 12, 'failed'));

test('a Project File feeds a Model resumed by Native CLI with registered declarations', t =>
  checkNativeSignedModel(t, 'project-file', 13, 'succeeded'));

// The acquired row and Model retain twelve objects, and the generated
// Content fills the last available slot before the named Result is prepared.
test('a selected HTTPS Site feeds a signed Model whose Result exceeds Store capacity over Native CLI', t =>
  checkNativeSignedModel(t, 'selected-https', 13, 'failed'));

async function checkNativeSignedModel(t: TestContext, source: SignedModelSource, storeObjects: number,
  expected: 'failed' | 'succeeded') {
  const {setup, program} = await signedModelFixture(t, source, 'local', storeObjects);
  const native = await nativeModelFixtureCommand(setup.hostRoot);
  const requestId = `signed-native-${source}-model`;
  const submissionFile = 'model-submission.json';
  const programFile = 'model-program.json';
  const {stdout: referenceWire} = await native('new-submission', '--request-id', requestId);
  const submissionRef: ReturnType<Client['newSubmission']> = JSON.parse(referenceWire);
  await writeFile(join(setup.hostRoot, submissionFile), referenceWire, {flag: 'wx', mode: 0o600});
  await writeFile(join(setup.hostRoot, programFile), JSON.stringify(program), {flag: 'wx', mode: 0o600});
  const producing = native('run', '--program-file', programFile, '--format', 'aql-json', '--json',
    '--submission-ref-file', submissionFile, '--request-id', requestId, '--operation-attempt-id', requestId);
  const response = JSON.parse((await producing).stdout);
  const waiting = response.state ?? response;
  assert.equal(waiting.status, 'waiting_checkpoint');
  const checkpoint = waiting.checkpoint?.checkpoint_id ?? waiting.checkpoint?.id;
  assert.equal(typeof checkpoint, 'string');
  assert.equal(setup.model?.calls(), 0);
  if (setup.calendar) assert.equal(setup.calendar.reads(), 1);
  await setup.project?.changeListing();

  const lookup: {ref: RunReference; phase: string; history: string; submissionRef: typeof submissionRef} =
    JSON.parse((await native('lookup-submission', '--submission-ref-file', submissionFile)).stdout);
  assert.equal(lookup.phase, 'ready');
  assert.equal(lookup.history, 'retained');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  const runFile = 'model-run.json';
  await writeFile(join(setup.hostRoot, runFile), JSON.stringify(lookup.ref), {flag: 'wx', mode: 0o600});
  const approval = native('approve', checkpoint, '--wait', '--json');
  const approved = await approval.catch((error: NodeJS.ErrnoException & {stderr?: string}) => {
    if (expected !== 'failed') throw error;
    assert.equal(error.code, 1);
    assert.match(error.stderr ?? '', /LocalResultPublicationNotReady/u);
    return undefined;
  });
  const refs = ['--ref-file', runFile, '--submission-ref-file', submissionFile];
  const checking = native('status', ...refs, '--json');
  const saved: {ref: RunReference; submissionRef: typeof submissionRef; state: Awaited<ReturnType<Execution['status']>>} =
    JSON.parse((await checking).stdout);
  assert.deepEqual(saved.ref, lookup.ref);
  assert.deepEqual(saved.submissionRef, submissionRef);
  assert.equal(saved.state.run_id, waiting.run_id);
  const pids = [producing.child.pid, approval.child.pid, checking.child.pid];
  const available = expected === 'succeeded';
  if (available) {
    assert(approved);
    const reply = JSON.parse(approved.stdout);
    assert.equal((reply.state ?? reply).run_id, waiting.run_id);
    assert.equal((reply.state ?? reply).status, 'succeeded');
    assert.equal(saved.state.status, 'succeeded');
    assert.equal(saved.state.control?.physical_stop, 'confirmed');
  } else {
    assertModelStoreCapacityFailure(saved.state);
    if (approved !== undefined) {
      const reply = JSON.parse(approved.stdout);
      assert.deepEqual(reply.state ?? reply, saved.state);
    }
  }
  const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
  const originals = readOriginalModelCalls(journal, lookup.ref.runDefinitionCid, 1);
  assert.equal(originals.runId, waiting.run_id);
  assert.deepEqual(originals.calls.map(call => call.kind), ['saved']);
  assert.equal(setup.model?.calls(), 1);
  const githubRequests = setup.api.seen().length;
  const expectedPublications = available ? {results: 1, payloads: 1} : {results: 0, payloads: 0};
  assert.deepEqual(modelPublicationCounts(journal), expectedPublications);
  let rows;
  if (available) {
    const reading = native('read', ...refs, '--result-name', 'answer', '--purpose', 'inspection',
      '--format', 'jsonl', '--attempt-id', 'native-file-model-answer-read', '--max-output-bytes', '65536');
    rows = (await reading).stdout.trimEnd().split('\n').map(line => JSON.parse(line));
    assert.deepEqual(rows, source === 'project-file'
      ? [{id: 'urgent', outcome: 'ok', value: {reason: null, risk: 'high'}}]
      : [{id: 'I_7', outcome: 'ok'}]);
    pids.push(reading.child.pid);
  }
  const cold = await readColdSaved({...setup.coldInput(lookup.ref, available), submissionRef,
    ...(!available && {expectedState: saved.state})}, 75_000);
  assert.equal(cold.runId, waiting.run_id);
  assert.equal(cold.status, expected);
  assert.equal(cold.resultAvailable, available);
  assert.deepEqual(cold.rows, rows);
  assert.deepEqual(modelPublicationCounts(journal), expectedPublications);
  assert.equal(setup.model?.calls(), 1);
  assert.deepEqual(readOriginalModelCalls(journal, lookup.ref.runDefinitionCid, 1), originals);
  assert.deepEqual(commentSends(setup.api), []);
  assert.equal(setup.api.seen().length, githubRequests);
  pids.push(cold.pid);
  assert(pids.every(pid => pid !== undefined && pid !== process.pid));
  assert.equal(new Set(pids).size, pids.length);
  if (setup.calendar) assert.equal(setup.calendar.reads(), 1);
  t.diagnostic(JSON.stringify({source, storeObjects, runId: cold.runId, pids, status: cold.status, rows,
    sourceReads: setup.calendar?.reads(),
    stop: saved.state.control?.physical_stop, modelSends: setup.model?.calls(), originalCalls: originals.calls.map(call => call.kind),
    ...expectedPublications, additionalGithubRequests: setup.api.seen().length - githubRequests}));
}

test('an existing combined Host publishes and observes a GitHub Effect with zero legacy SQLite opens', async t => {
  // Nine original Model files, five Effect custody objects and three
  // Result payload reservations coexist before the Effect returns its custody.
  const setup = await installation(t, {existingCombined: true, storeObjects: 17});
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
  await host.close();
  const approving = await setup.openHost();
  const attached = await approve(setup, approving, execution);
  const done = await appliedCommentState(setup, attached);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  await approving.close();
  const priorRequests = setup.api.seen().length;
  const saved = await setup.coldSaved(execution.ref, true, true);
  assert.equal(saved.runId, done.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(saved.rows, [{node_id: 'I_7', comment: 'hello from actql'}]);
  await assertAppliedCommentHistory(setup, saved, execution.ref);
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
    const setup = await installation(t, {adoptedTransport});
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
  await first.close();
  const approving = await setup.openHost();
  const attached = await approve(setup, approving, execution);
  const done = await appliedCommentState(setup, attached);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  assert.equal(done.result_available, false);
  await assert.rejects(attached.result('answer').all(), {code: 'ResultAccessDenied', rowsYielded: 0});
  await approving.close();

  const priorRequests = setup.api.seen().length;
  const saved = await setup.coldSaved(execution.ref, false, true);
  assert.equal(saved.runId, done.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.equal(saved.resultAvailable, false);
  await assertAppliedCommentHistory(setup, saved, execution.ref);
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
    const options = await setup.httpOptions();
    const incomplete = {...options, authorization: {...options.authorization,
      reviewReaders: ['reviewer-principal'], leaseMs: 10_000, resumeAfterAnswer: false}};
    await assert.rejects(openInstalledRemoteHttpHost(incomplete),
      {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
    assert.deepEqual(sqliteOpens.slice(before).filter((path: string) => basename(path) === 'client.sqlite3'), []);
    assert.deepEqual(commentSends(setup.api), []);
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
  const setup = await installation(t);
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
    await first.close();
    const approving = await setup.openHost();
    const attached = await approve(setup, approving, execution);
    const state = await appliedCommentState(setup, attached);
    const fault = failFirstCombinedJournalClose(realpathSync(setup.hostRoot), t.mock);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    await waitFor(async () => (await attached.status()).control?.physical_stop === 'confirmed');
    fault.arm();
    const unrelated = new DatabaseSync(join(setup.hostRoot, '..', 'unrelated-test.sqlite3'));
    unrelated.prepare('SELECT 1').get();
    unrelated.close();
    assert.equal(unrelated.isOpen, false);
    await assert.rejects(approving.close(), {code: 'ClientCleanupPending'});
    fault.assertPending();
    await approving.close();
    fault.assertClosed();
    assert.equal(commentSends(setup.api).length, 1);
  });

async function assertNativeEffectFailure(setup: Installation, state: Awaited<ReturnType<Execution['status']>>) {
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', resolveGithubClientPackage('@actql/local-node')));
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
    const setup = await installation(t, {adoptedTransport});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const client = await host.as('owner-token');
    const failed = [];
    for (const subject of ['PR_8', 'I_B1', 'I_GONE']) {
      const submissionRef = client.newSubmission({nonce: `comment-${subject}`});
      const run = await client.run(setup.program([{node_id: subject, comment: 'hello'}]),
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
    const setup = await installation(t);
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
  test(`an Account allow applies one comment without approval over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {commit: 'allow', adoptedTransport});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const rows = [{node_id: 'I_7', comment: 'hello'}];
    const {execution, state, submissionRef} = await submitted(setup, host, 'comment-allow', rows);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.checkpoint, undefined);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await execution.result('answer').all(), rows);
    assert.deepEqual(commentSends(setup.api).map(({variables}) =>
      [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', 'hello']]);
    assert.deepEqual(setup.state.comments.map(({subjectId, body}) =>
      [subjectId, logicalCommentBody(body)]), [['I_7', 'hello']]);

    await host.close();
    const requests = setup.api.seen().length;
    const cold = await readColdSaved({...setup.coldInput(execution.ref, true),
      submissionRef, expectedState: state});
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, state.run_id);
    assert.deepEqual(cold.rows, rows);
    assert.equal(setup.api.seen().length, requests);
  });
}

test('an Effect input altered after approval is refused before any send',
  async t => {
    const setup = await installation(t);
    const first = await setup.openHost();
    const {execution, state: waiting} = await submitted(setup, first, 'comment-altered',
      [{node_id: 'I_7', comment: 'hello'}]);
    const preview = requireGithubCommentPreview(waiting);
    await first.close();
    await stopAtEffectCommit(setup, execution, preview);
    await damageRetainedEffectResult(setup.hostRoot, execution.ref.runDefinitionCid, 'altered');
    const reopened = await setup.openHost();
    const original = await (await reopened.as('owner-token')).attach(execution.ref);
    const state = await original.reconcile();
    assert.deepEqual(original.ref, execution.ref);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(commentSends(setup.api).length, 0);
    assert.equal(setup.state.comments.length, 0);
  });

test('a different comment body for the same submission leaves its only dispatch unchanged', async t => {
  const setup = await installation(t);
  const first = await setup.openHost();
  const client = await first.as('owner-token');
  const submissionRef = client.newSubmission({nonce: 'comment-original-body'});
  const options = {format: 'json' as const, submissionRef};
  const body = 'caf\u00e9';
  const original = setup.program([{node_id: 'I_7', comment: body}]);
  const changed = setup.program([{node_id: 'I_7', comment: 'cafe\u0301'}]);
  const execution = await client.run(original, options);
  const held = await waitFor(async () => {
    const state = await execution.status();
    return state.status === 'waiting_checkpoint' ? state : undefined;
  });
  await assert.rejects(client.run(changed, options), {code: 'SubmissionConflict'});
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
  await assert.rejects(retry.run(changed, options), {code: 'SubmissionConflict'});
  const retained = await retry.run(original, options);
  assert.deepEqual(retained.ref, execution.ref);
  assert.equal((await retained.status()).status, 'succeeded');
  assert.deepEqual(await retained.result('answer').all(), [{node_id: 'I_7', comment: body}]);
  assert.equal(setup.api.seen().length, providerRequests);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', body]]);
  assert.deepEqual(originalDispatches(), dispatches);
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

function fileResultCapacityProgram() {
  const fixture = nativeJoinedFileInput();
  const program = JSON.stringify({version: 'actql/0.1', id: 'file-result-store-capacity', stages: [fixture.source],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
  return {program, expected: [{id: 'I_7', ...fixture.expectedInput}]};
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`the declared File Result reads both originals with funded evidence over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adoptedTransport, fileInput: 'rows'});
    const {program, expected} = fileResultCapacityProgram();
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    try {
      const client = await host.as('owner-token');
      for (const nonce of ['file-result-capacity-first', 'file-result-capacity-second']) {
        const execution = await client.run(program, {format: 'json', submissionRef: client.newSubmission({nonce})});
        assert.equal((await execution.wait({until: 'terminal', signal: AbortSignal.timeout(60_000)})).status, 'succeeded');
        assert.deepEqual(await execution.result('answer').all(), expected);
      }
    } finally {await host.close();}
    assert.deepEqual(commentSends(setup.api), []);
  });
}

for (const entrance of ['local', 'https', 'native'] as const) {
  test(`a declared File feeds a Result whose Store capacity refusal keeps the original Run over ${entrance}`, async t => {
    const adoptedTransport = entrance === 'https' ? 'https' : 'local';
    const setup = await installation(t, {adoptedTransport, fileInput: 'rows', resultStoreBytes: {total: 300, perResult: 160}});
    const {program} = fileResultCapacityProgram();
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const client = await host.as('owner-token');
    const signal = AbortSignal.timeout(60_000);
    const successful = [];
    for (const nonce of ['file-result-capacity-first', 'file-result-capacity-second']) {
      const execution = await client.run(program, {format: 'json', submissionRef: client.newSubmission({nonce}), signal});
      assert.equal((await execution.wait({until: 'terminal', signal})).status, 'succeeded');
      // Even the first 130-byte payload leaves too little space for its read packet.
      await assert.rejects(execution.result('answer').all(), {code: 'ResultReadFailed', rowsYielded: 0});
      successful.push(execution.ref);
    }
    const journal = join(setup.hostRoot, 'state', 'client.sqlite3');
    function savedCounts() {
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        const counts = db.prepare(`SELECT
          count(*) FILTER (WHERE namespace = 'client_runs') AS runs,
          count(*) FILTER (WHERE namespace = 'public_index') AS results,
          count(*) FILTER (WHERE namespace = 'publication_payload') AS payloads
          FROM actql_records`).get();
        const capacity = db.prepare(`SELECT sum(reserved_objects) AS objects, sum(reserved_bytes) AS bytes
          FROM actql_capacity WHERE namespace = 'publication_payload'`).get();
        for (const table of ['actql_records', 'actql_capacity']) {
          assert.equal(db.prepare(`SELECT count(*) AS n FROM ${table} WHERE namespace = 'client_local_read_evidence'`).get()!.n, 0);
        }
        return {...counts, ...capacity};
      } finally {db.close();}
    }
    const retained = {results: 2, payloads: 2, objects: 2, bytes: 260};
    assert.deepEqual(savedCounts(), {runs: 2, ...retained});

    const nonce = 'file-result-capacity-third';
    let submissionRef: ReturnType<Client['newSubmission']>;
    let ref: RunReference;
    let state: Awaited<ReturnType<Execution['status']>>;
    let producerPid = process.pid;
    if (entrance === 'native') {
      await host.close();
      const native = await nativeModelFixtureCommand(setup.hostRoot);
      const {stdout: issued} = await native('new-submission', '--request-id', nonce);
      submissionRef = JSON.parse(issued);
      await writeFile(join(setup.hostRoot, 'capacity-submission.json'), issued, {flag: 'wx', mode: 0o600});
      await writeFile(join(setup.hostRoot, 'capacity-program.json'), program, {flag: 'wx', mode: 0o600});
      const producer = native('run', '--program-file', 'capacity-program.json', '--format', 'aql-json', '--json',
        '--submission-ref-file', 'capacity-submission.json', '--request-id', nonce, '--operation-attempt-id', nonce);
      assert.ok(producer.child.pid);
      producerPid = producer.child.pid;
      await producer.catch((error: NodeJS.ErrnoException) => assert.equal(typeof error.code, 'number'));
      const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', 'capacity-submission.json')).stdout);
      assert.equal(lookup.phase, 'ready');
      assert.equal(lookup.history, 'retained');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      ref = lookup.ref;
      await writeFile(join(setup.hostRoot, 'capacity-ref.json'), JSON.stringify(ref), {flag: 'wx', mode: 0o600});
      const observer = native('status', '--ref-file', 'capacity-ref.json',
        '--submission-ref-file', 'capacity-submission.json', '--json');
      assert.notEqual(observer.child.pid, producerPid);
      const saved = JSON.parse((await observer).stdout);
      assert.deepEqual(saved.ref, ref);
      assert.deepEqual(saved.submissionRef, submissionRef);
      state = saved.state;
    } else {
      submissionRef = client.newSubmission({nonce});
      const execution = await client.run(program, {format: 'json', submissionRef, signal});
      ref = execution.ref;
      state = await execution.wait({until: 'terminal', signal});
      await assert.rejects(execution.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      await host.close();
    }
    assertModelStoreCapacityFailure(state);
    assert.ok(successful.every(original => original.runDefinitionCid !== ref.runDefinitionCid));
    const counts = {runs: 3, ...retained};
    assert.deepEqual(savedCounts(), counts);
    function starts() {
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        return db.prepare(`SELECT record_key, revision FROM actql_records
          WHERE namespace = 'client_run_execution_decisions' ORDER BY record_key`).all();
      } finally {db.close();}
    }
    const decisions = starts();
    assert.equal(decisions.length, 3);
    const cold = await readColdSaved({...setup.coldInput(ref, false), submissionRef, expectedState: state}, 75_000);
    assert.notEqual(cold.pid, process.pid);
    assert.notEqual(cold.pid, producerPid);
    assert.deepEqual(starts(), decisions);
    assert.equal(cold.runId, state.run_id);
    assert.deepEqual(savedCounts(), counts);
    assert.deepEqual(commentSends(setup.api), []);
  });
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`a declared File feeds the registered GitHub comment in the same Run over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adoptedTransport, fileInput: 'rows'});
    const fixture = nativeJoinedFileInput();
    const program = JSON.stringify({version: 'actql/0.1', id: 'file-to-comment',
      stages: [{...fixture.source, effects: {comment: {create: {
        target: setup.mapping.target, mapping: setup.mapping.mappingRef, from: {result: 'rows'},
      }}}}], results: {answer: {from: {stage: 'source', result: 'rows'}}}});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const client = await host.as('owner-token');
    const ref = client.newSubmission({nonce: 'file-to-comment'});
    const run = await client.run(program, {format: 'json', submissionRef: ref});
    const waiting = await waitFor(async () => {
      const state = await run.status();
      return state.status === 'running' ? undefined : state;
    });
    const preview = requireGithubCommentPreview(waiting);
    assert.equal(commentSends(setup.api).length, 0);
    await resolveAdoptedComment(setup, host, run, preview, adoptedTransport, 'approved');
    const completed = await run.wait({until: 'terminal', signal: AbortSignal.timeout(10_000)});
    assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
    assert.deepEqual(commentSends(setup.api).map(receipt => [receipt.variables.subjectId,
      logicalCommentBody(receipt.variables.body)]), [['I_7', fixture.expectedInput.notes]]);
    const expected = [{id: 'I_7', ...fixture.expectedInput}];
    assert.deepEqual(await run.result('answer').all(), expected);
    await host.close();
    const requestCount = setup.api.seen().length;
    const saved = await setup.coldSaved(run.ref, true);
    assert.notEqual(saved.pid, process.pid);
    assert.equal(saved.runId, completed.run_id);
    assert.deepEqual(saved.rows, expected);
    assert.equal(setup.api.seen().length, requestCount);
  });

  for (const [modelInput, commit, storeObjects] of [
    ['file', 'delegate', 18], ['file', 'delegate', 16],
    ['values', 'delegate', undefined], ['values', 'allow', undefined], ['values', 'deny', undefined],
  ] as const) {
    const inputs = modelInput === 'values' ? ' from values' : '';
    const decision = commit === 'delegate' ? '' : ` with Account ${commit}`;
    const capacity = storeObjects === 16 ? ' with one Store object short' : '';
    test(`a Model Result feeds the registered GitHub comment${inputs} in the same Run over ${adoptedTransport}${decision}${capacity}`, async t => {
      const fromFile = modelInput === 'file';
      const setup = await installation(t, {adoptedTransport, commit,
        ...(storeObjects === undefined ? {} : {storeObjects}),
        ...(fromFile ? {fileInput: 'model'} : {valuesModel: true})});
      assert.ok(setup.model);
      const {source} = nativeJoinedFileInput();
      const key = fromFile ? 'id' : 'node_id';
      const body = fromFile ? 'notes' : 'comment';
      const risk = {property: {value: {field: 'value'}, name: 'risk'}};
      const text = {type: 'string', nullable: false};
      const input = fromFile ? {
        inputs: {account: {result: {stage: 'accounts', result: 'rows'}},
          usage: {result: {stage: 'usage', result: 'rows'}}},
        seed: source.steps[0],
      } : {
        inputs: {},
        seed: {values: {schema: {[key]: text, [body]: text},
          rows: [{[key]: 'I_7', [body]: 'urgent'}]}, as: 'joined'},
      };
      const program = JSON.stringify({
        version: 'actql/0.1',
        id: `${modelInput}-model-to-comment`,
        stages: [
          ...(fromFile ? [
            {id: 'accounts', inputs: {source: source.inputs.account},
              steps: [{select: ['id', 'notes'], as: 'selected'}],
              results: {rows: {from: 'selected', fields: ['id', 'notes']}}},
            {id: 'usage', inputs: {source: source.inputs.usage},
              steps: [{select: ['id', 'active_users', 'trend'], as: 'selected'}],
              results: {rows: {from: 'selected', fields: ['id', 'active_users', 'trend']}}},
          ] : []),
          {id: 'model', inputs: input.inputs,
            steps: [
              input.seed,
              {from: 'joined', assert_rows: {unique_by: [key]}, as: 'unique'},
              {infer: {contract: 'model-task:packed-risk.v1', key,
                input: {text: {field: body}}}, as: 'inferred'},
              {filter: {eq: [risk, {literal: 'high'}]}},
              {derive: {[body]: risk}},
              {select: [key, body], as: 'selected'},
            ],
            results: {rows: {from: 'selected', fields: [key, body]}},
            effects: {comment: {create: {
              target: setup.mapping.target, mapping: setup.mapping.mappingRef, from: {result: 'rows'},
            }}}},
        ],
        results: {answer: {from: {stage: 'model', result: 'rows'}}},
      });
      const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
      const client = await host.as('owner-token');
      const submissionRef = client.newSubmission({nonce: 'model-to-comment'});
      const run = await client.run(program, {format: 'json', submissionRef});
      const waiting = await waitFor(async () => {
        const state = await run.status();
        return state.status === 'running' ? undefined : state;
      });
      assert.equal(setup.model.calls(), 1);
      const terminalSources = () => {
        const {sources} = readCommentSourceCapacity(setup.hostRoot, run.ref.runDefinitionCid);
        assert(sources.every(({holding, capacity}) => holding === undefined && capacity === undefined));
        return sources;
      };
      if (storeObjects === 16 || commit === 'deny') {
        assert.equal(waiting.status, 'failed', JSON.stringify(waiting));
        assert.equal(waiting.control?.physical_stop, 'confirmed');
        assert.equal(waiting.checkpoint, undefined);
        if (storeObjects === 16) {
          assert.equal(waiting.result_available, false);
          assert.deepEqual(waiting.terminal_error, {code: 'ACTQL_E_UNPUBLISHED_RUN',
            message: 'Saving the Effect review exceeded the Store capacity.'});
        } else {
          assert.equal(waiting.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
        }
        assert.deepEqual(commentSends(setup.api), []);
        const retired = storeObjects === 16 ? terminalSources() : undefined;
        await host.close();
        const requests = setup.api.seen().length;
        const cold = await readColdSaved({...setup.coldInput(run.ref, false), submissionRef, expectedState: waiting});
        assert.notEqual(cold.pid, process.pid);
        assert.equal(cold.runId, waiting.run_id);
        assert.equal(setup.api.seen().length, requests);
        assert.equal(setup.model.calls(), 1);
        if (retired) assert.deepEqual(terminalSources(), retired);
        return;
      }
      // The Review retains 17 objects. Publication adds the exact Result payload.
      const beforeApproval = storeObjects === 18
        ? readCommentSourceCapacity(setup.hostRoot, run.ref.runDefinitionCid) : undefined;
      if (beforeApproval) {
        assert.equal(beforeApproval.objects, 17);
        for (const {holding, capacity} of beforeApproval.sources) {
          assert(typeof holding?.bytes === 'number' && holding.bytes > 0);
          assert.equal(holding.revision, 0);
          assert(capacity);
          assert.equal(capacity.objects, 1);
          assert.equal(capacity.bytes, holding.bytes);
        }
      }
      if (commit === 'delegate') {
        const preview = requireGithubCommentPreview(waiting);
        assert.deepEqual(commentSends(setup.api), []);
        await resolveAdoptedComment(setup, host, run, preview, adoptedTransport, 'approved');
        assert.equal(waiting.run_id, preview.runId);
      } else {
        assert.equal(waiting.checkpoint, undefined);
        assert.equal(waiting.control?.physical_stop, 'confirmed');
      }
      const completed = commit === 'allow' ? waiting : await appliedCommentState(setup, run);
      assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
      assert.equal(completed.run_id, waiting.run_id);
      const rows = [{[key]: 'I_7', [body]: 'high'}];
      assert.deepEqual(await run.result('answer').all(), rows);
      assert.deepEqual(commentSends(setup.api).map(receipt => [receipt.variables.subjectId,
        logicalCommentBody(receipt.variables.body)]), [['I_7', 'high']]);
      const retired = beforeApproval?.sources.map(source => ({...source, holding: undefined, capacity: undefined}));
      if (retired) {
        assert.equal(completed.control?.physical_stop, 'confirmed');
        assert.deepEqual(terminalSources(), retired);
      }
      await host.close();
      const beforeColdRead = setup.api.seen().length;
      const saved = await setup.coldSaved(run.ref, true);
      assert.notEqual(saved.pid, process.pid);
      assert.equal(saved.runId, completed.run_id);
      assert.deepEqual(saved.rows, rows);
      assert.equal(setup.api.seen().length, beforeColdRead);
      assert.equal(setup.model.calls(), 1);
      if (retired) assert.deepEqual(terminalSources(), retired);
    });
  }
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`an Account deny stops a comment without an approval checkpoint over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {commit: 'deny', adoptedTransport});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const {execution, state, submissionRef} = await submitted(setup, host, 'comment-deny',
      [{node_id: 'I_7', comment: 'hello'}]);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
    assert.equal(state.checkpoint, undefined);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(commentSends(setup.api), []);
    assert.deepEqual(setup.state.comments, []);

    await host.close();
    const requests = setup.api.seen().length;
    const cold = await readColdSaved({...setup.coldInput(execution.ref, false),
      submissionRef, expectedState: state});
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, state.run_id);
    assert.equal(setup.api.seen().length, requests);
  });
}

function githubIssueCommentProgram(mapping: Installation['mapping']) {
  const fields = ['node_id', 'comment'];
  return JSON.stringify({version: 'actql/0.1', id: 'issue-to-comment', stages: [{
    id: 'source', inputs: {issues: {connector: 'gh-hello', resource: 'issues'}},
    steps: [{filter: 'number > 0'}, {select: ['number', 'node_id', 'title'], as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['node_id', 'title']}},
  }, {
    id: 'comment', inputs: {issues: {result: {stage: 'source', result: 'rows'}}},
    steps: [{derive: {comment: {field: 'title'}}, as: 'selected'}],
    results: {rows: {from: 'selected', fields}},
    effects: {comment: {create: {target: mapping.target,
      mapping: mapping.mappingRef, from: {result: 'rows'}}}},
  }], results: {answer: {from: {stage: 'comment', result: 'rows'}}}});
}

test('Native CLI submits a GitHub comment from an adopted HTTP issue and SDK reads it cold', async t => {
  const issue = {node_id: 'I_7', comment: 'title from the original HTTP issue'};
  const setup = await installation(t, {commit: 'allow', adoptedTransport: 'local', issueSource: issue});
  const document = githubIssueCommentProgram(setup.mapping);
  const beforeCheck = setup.api.seen().length;
  const {native, submit, submissionFile, submissionRef} =
    await prepareNativeCommentSubmission(setup, 'native-issue-to-comment', [], document);
  assert.equal(setup.api.seen().length, beforeCheck);
  const producer = submit();
  const state: Awaited<ReturnType<Execution['status']>> = JSON.parse((await producer).stdout);
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.checkpoint, undefined);
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(issueReads(setup.api).length, 1);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [[issue.node_id, issue.comment]]);

  const requests = setup.api.seen().length;
  const lookup: {ref: RunReference} = JSON.parse((await native('lookup-submission',
    '--submission-ref-file', submissionFile)).stdout);
  // The CLI reports publication before verification. The cold SDK status
  // verifies the retained Result without advancing the Run control revision.
  assert.equal(state.result_available, false);
  assert.deepEqual(state.result_availability, {
    answer: {state: 'unknown', reason: 'verification_pending', observed_at: state.updated_at},
  });
  assert.deepEqual(state.next_action, {kind: 'refresh_availability', results: ['answer']});
  const saved = await readColdSaved({...setup.coldInput(lookup.ref, true), submissionRef, expectedState: {
    ...state, revision: state.revision + 1, result_available: true,
    result_availability: {answer: {state: 'available', reason: 'confirmed_present', observed_at: state.updated_at}},
    next_action: {kind: 'read_result', results: ['answer']},
  }});
  assert.notEqual(saved.pid, producer.child.pid);
  assert.notEqual(saved.pid, process.pid);
  assert.equal(saved.runId, state.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(saved.rows, [issue]);
  assert.equal(setup.api.seen().length, requests);
});

test('SDK submits a GitHub comment from an adopted HTTP issue and reads it cold', async t => {
  const issue = {node_id: 'I_7', comment: 'title from the original HTTP issue'};
  const setup = await installation(t, {commit: 'allow', adoptedTransport: 'local', issueSource: issue});
  const document = githubIssueCommentProgram(setup.mapping);
  const host = await setup.openLocal();
  const client = await host.as();
  const beforeCheck = setup.api.seen().length;
  const checked = await client.check(JSON.parse(document), {kind: 'program', scope: 'bound_input'});
  assert.equal(checked.outcome, 'completed', JSON.stringify(checked));
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.equal(setup.api.seen().length, beforeCheck);

  const submissionRef = client.newSubmission({nonce: 'sdk-issue-to-comment'});
  const execution = await client.run(document, {format: 'json', submissionRef});
  const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(10_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.checkpoint, undefined);
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(issueReads(setup.api).length, 1);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [[issue.node_id, issue.comment]]);
  const result = execution.result('answer');
  assert.deepEqual(await result.all(), [issue]);
  const expectedResult = await result.describe();
  await host.close();

  const requests = setup.api.seen().length;
  const saved = await readColdSaved({...setup.coldInput(execution.ref, true), submissionRef, expectedResult});
  assert.notEqual(saved.pid, process.pid);
  assert.equal(saved.runId, state.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(saved.rows, [issue]);
  assert.equal(setup.api.seen().length, requests);
});

test('Native CLI submits an Account-allowed GitHub comment without Review and reads its retained Result', async t => {
  const setup = await installation(t, {commit: 'allow', adoptedTransport: 'local'});
  const rows = [{node_id: 'I_7', comment: 'allowed for the Native CLI'}];
  const {native, submit, submissionFile, submissionRef} =
    await prepareNativeCommentSubmission(setup, 'native-comment-allow', rows);
  const producer = submit();
  const first: Awaited<ReturnType<Execution['status']>> = JSON.parse((await producer).stdout);
  assert.equal(first.status, 'succeeded', JSON.stringify(first));
  assert.equal(first.checkpoint, undefined);
  assert.equal(first.control?.physical_stop, 'confirmed');
  const targetOperations = setup.api.seen()
    .filter(entry => entry.pathname === '/graphql')
    .map(entry => JSON.parse(entry.body) as Recorded)
    .filter(({query}) => /^(?:query ActqlCommentSubject|mutation ActqlAddComment)\(/u.test(query));
  assert.deepEqual(targetOperations.map(({query, variables}) =>
    query.startsWith('query ') ? ['read', variables.id] : ['write', variables.subjectId]),
  [['read', 'I_7'], ['read', 'I_7'], ['write', 'I_7']],
  'Preview and immediate preflight both check the original subject before the single write');
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', rows[0].comment]]);
  assert.deepEqual(setup.state.comments.map(({subjectId, body}) =>
    [subjectId, logicalCommentBody(body)]), [['I_7', rows[0].comment]]);

  const requests = setup.api.seen().length;
  const lookingUp = native('lookup-submission', '--submission-ref-file', submissionFile);
  const lookup: {phase: string; history: string; submissionRef: typeof submissionRef; ref: RunReference} =
    JSON.parse((await lookingUp).stdout);
  assert.equal(lookup.phase, 'ready');
  assert.equal(lookup.history, 'retained');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  assert.ok(lookup.ref);

  const runFile = 'native-allowed-run.json';
  await writeFile(join(setup.hostRoot, runFile), JSON.stringify(lookup.ref), {flag: 'wx', mode: 0o600});
  const refs = ['--ref-file', runFile, '--submission-ref-file', submissionFile];
  const checking = native('status', ...refs, '--json');
  const saved: {ref: RunReference; submissionRef: typeof submissionRef; state: typeof first} =
    JSON.parse((await checking).stdout);
  assert.deepEqual(saved.submissionRef, submissionRef);
  assert.deepEqual(saved.ref, lookup.ref);
  assert.equal(saved.state.run_id, first.run_id);
  assert.equal(saved.state.status, 'succeeded');
  assert.equal(saved.state.checkpoint, undefined);
  // The separate status and read calls verify the retained stop and Result.
  assert.equal(saved.state.control?.physical_stop, 'confirmed');
  assert.deepEqual(saved.state.control, first.control);

  const reading = native('read', ...refs, '--result-name', 'answer', '--purpose', 'inspection',
    '--format', 'jsonl', '--attempt-id', 'native-comment-allow-read', '--max-output-bytes', '65536');
  const {stdout} = await reading;
  assert.deepEqual(stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  const pids = [producer.child.pid, lookingUp.child.pid, checking.child.pid, reading.child.pid];
  assert(pids.every(pid => pid !== undefined && pid !== process.pid));
  assert.equal(new Set(pids).size, pids.length);
  assert.equal(setup.api.seen().length, requests);
  t.diagnostic(JSON.stringify({pids, runId: first.run_id, requests,
    mutations: commentSends(setup.api).length, additionalProviderRequests: setup.api.seen().length - requests}));
});
