// The installed Salesforce Effect behind the standard Remote HTTP Host and the
// public Client: submit, Preview, approval of the whole Set, Host restart,
// current checks, writes and the Named Result. The org is a local HTTPS mock.
import assert from 'node:assert/strict';
// The public update acceptance runs with the installed Effect's Host tests.
import './update-effect.acceptance.test.mjs';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import fsPromises, {mkdir, mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {connect, getSubmissionOutcome, type CheckpointSummary, type RunReference, type SubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {canonicalJson, createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {submittedRequestId} from '../../../host-node/fixtures/submitted-request-id.mjs';
import {openInstalledRemoteHttpHost} from
  '../../../host-node/embedded-local.mjs';
import {createInstalledEffectSite} from
  '../../../host-node/installed-effect-site.mjs';
import {salesforceEffectSiteHooks} from
  '../host/installed-salesforce-effect-hooks.mjs';
import {effectProgram, installedEffect, moon, salesforceMoon} from
  './installed-salesforce-effect.fixture.mjs';
import {installSalesforceAuthorization, installedSalesforceSiteBinding,
  loadInstalledSalesforceSite} from '../host/installed-salesforce-site.mjs';
import type {createAuthorizationGate, requireAuthorizedDispatch} from '../../../host-common/authorization-gate.mjs';
import {createHostObservationConnection} from '../../../host-common/observation.mjs';
import {recordCheckpointApproval} from '../../../host-common/checkpoint-approval.mjs';
import {releaseCompletedRunPreparedPayloads} from '../../../host-common/completed-run-publication.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from
  '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {observeEffectInput} from '../../../../scripts/fixtures/observe-effect-input-retirement.mjs';
import {unusedNotionFixture} from '../../../host-node/fixtures/unused-notion-source.fixture.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type FixtureOptions = NonNullable<Parameters<typeof installedEffect>[1]>;
type HostOptions = Parameters<typeof openInstalledRemoteHttpHost>[0];
type HostAuthorization = NonNullable<HostOptions['authorization']>;
type EffectSite = ReturnType<typeof createInstalledEffectSite>;
type EffectHooks = ReturnType<typeof salesforceEffectSiteHooks>;
type ExecuteFacts = Parameters<EffectSite['execute']>[0];
type ResumeFacts = Parameters<EffectSite['resume']>[0];
type SiteCapture = Awaited<ReturnType<EffectHooks['prepareCaptured']>>;
type JournalCapture = Extract<SiteCapture, {captureWire: string}>;
type JournalResultOwner = NonNullable<JournalCapture['storedResults']['results'][number]['prepared']>;
type HookFacts = Parameters<EffectHooks['prepareCaptured']>[0];
type Diagnostic = {name: string; detail: unknown};
type GateResult = 'allow' | 'deny' | 'delegate';
type Configuration = {commit?: GateResult; read?: GateResult; denied?: string[]};
type SiteFault = {hooks?(hooks: EffectHooks): EffectHooks;
  facts?<T extends object>(facts: T, path: 'execute' | 'resume'): T;
  observeFailure?(error: unknown): unknown};
type Decide = NonNullable<NonNullable<Parameters<typeof createAuthorizationGate>[0]>['decide']>;
type DecisionCall = {view: Parameters<Decide>[0]; signal: AbortSignal; settle(value: unknown): void};
type RemoteOptions = Partial<Pick<HostOptions, 'beforeDispatch' | 'observation' |
  'sourceProfilePaths' | 'resolveSourceSecret'>> &
  {decide?: Decide; resumeAfterAnswer?: boolean; configuration?: string; loseResolveReply?: boolean;
    decisionOptions?: Partial<HostAuthorization>; instrument?: SiteFault; combinedSite?: boolean;
    loadOptions?: Parameters<Installation['load']>[1]};
type Client = Awaited<ReturnType<typeof connect>>;
type ReplyDecision = Extract<Parameters<Client['resolveCheckpoints']>[0][number], {decision: string}>['decision'];
type SignedAnswers = Awaited<ReturnType<Client['resolveCheckpoints']>>['signed'];
type Execution = Awaited<ReturnType<Client['startSource']>>;
type RunCheckpointSubject = Extract<CheckpointSummary['subject'], {runId: string}>;
type Site = Awaited<ReturnType<typeof loadInstalledSalesforceSite>>;
type TargetParameters = Parameters<Site['admitCheckpointEffectTargetRead']>;
type CleanupHandle = {status(): {pending: readonly string[]}; retry(): Promise<unknown>};
type Setup = Awaited<ReturnType<typeof setup>>;
type ObservedFailure = Error & {code?: string; authorization?: unknown; cleanupPending?: boolean;
  primaryFailure?: ObservedFailure; cause?: ObservedFailure; completionFailure?: unknown; cleanupDiagnostic?: unknown;
  cleanupHandle?: CleanupHandle; cleanupErrors?: (ObservedFailure & {owner: string; error?: ObservedFailure})[];
  failures?: {cleanup?: ObservedFailure}[]};
type CleanupFailure = ObservedFailure & {cleanupHandle: CleanupHandle};
type LostResolution = ObservedFailure & {signed: SignedAnswers};

const repository = fileURLToPath(new URL('../../../../', import.meta.url));
const scratch = join(repository, '_build', 'salesforce-effect-host');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
  '-subj', '/CN=salesforce-effect-host-fixture',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'host.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'host.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
test.after(() => process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'
  ? console.error(`Salesforce Effect Host TLS custody retained: ${tlsRoot}`)
  : rm(tlsRoot, {recursive: true, force: true}));

// The Host's principal and its one account configuration: the Host and the
// installed Site decide under the same admitted text.
const owner = userInfo().username;
const orgId = '00D000000000001EAA';
const connection = `salesforce:${orgId}`;
const resources = ['Other_Record__c', 'Test_Record__c'];
function hostConfiguration({commit = 'delegate', read = 'allow', denied = []}: Configuration = {}) {
  const entries = [
    ...resources.flatMap(resource => [
      {entry_id: `${resource.toLowerCase().replaceAll('_', '-')}-effect`,
        outcome: denied.includes(resource) ? 'deny' : commit,
        principal: {all: true}, connection: {any_of: [connection]},
        resource: {any_of: [resource]}, operation: {any_of: ['effect']},
        exclusions: []},
      {entry_id: `${resource.toLowerCase().replaceAll('_', '-')}-read`,
        outcome: read, principal: {all: true},
        connection: {any_of: [connection]}, resource: {any_of: [resource]},
        operation: {any_of: ['read']}, exclusions: []}]),
    {entry_id: 'run-acceptance', outcome: 'allow', principal: {all: true},
      connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}, exclusions: []},
    {entry_id: 'host-observation', outcome: 'allow', principal: {any_of: [owner]},
      connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/answer', 'run']},
      operation: {any_of: ['read']}, exclusions: []},
  ].sort((a, b) => a.entry_id < b.entry_id ? -1 : 1);
  return canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'salesforce-effect-host', entries});
}

const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const reviewers = [{keyId: 'reviewer-key', reviewerId: 'reviewer',
  principalId: 'reviewer-principal', publicKey: pem(reviewerKeys.publicKey)}];
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)};
const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal']]);

// One Host process over `directory` with the installed Effect as loaded now.
async function remoteHost(t: TestContext, installation: Installation, directory: string, {configuration,
  resumeAfterAnswer = true, beforeDispatch, decide, loseResolveReply = false, sourceProfilePaths, resolveSourceSecret,
  decisionOptions = {}, instrument, loadOptions,
  combinedSite = instrument?.facts === undefined && instrument?.observeFailure === undefined,
  observation}: RemoteOptions = {}) {
  // The Host and its installed Site run under the same account text.
  const effect = await installation.load({
    accountConfigurationWire: configuration}, loadOptions);
  const hooks = salesforceEffectSiteHooks(effect);
  // The real Host's original key installation owns persisted private
  // evidence across these restarts; an arbitrary fixture Buffer cannot
  // replace the Result constructor's independently selected original key.
  const site = createInstalledEffectSite({
    ...(instrument?.hooks?.(hooks) ?? hooks)} as unknown as Parameters<typeof createInstalledEffectSite>[0]);
  const effectInstallation = combinedSite ? site : {...site,
    async execute(facts: ExecuteFacts) {
      try {
        return await site.execute(instrument?.facts?.(facts, 'execute') ?? facts);
      }
      catch (error) { instrument?.observeFailure?.(error); throw error; }
    },
    async resume(facts: ResumeFacts) {
    try { return await site.resume(instrument?.facts?.(facts, 'resume') ?? facts); }
    catch (error) {
      diagnostics.push({name: 'resume_error', detail: {code: (error as ObservedFailure).code,
        authorization: (error as ObservedFailure).authorization}});
      throw error;
    }
  }};
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
  try {
    host = await openInstalledRemoteHttpHost({
    directory: join(directory, 'state'),
    authenticate: header => tokens.get(header?.replace(/^Bearer /u, '') as string),
    beforeDispatch, effectInstallation, observation, sourceProfilePaths, resolveSourceSecret,
    authorization: {accountConfiguration: configuration, reviewers,
      ...(decide === undefined ? {} : {decide}),
      ...decisionOptions,
      observe: (name: string, detail: unknown) => diagnostics.push({name,
        detail: (detail as ObservedFailure | undefined)?.stack ?? (detail as ObservedFailure | undefined)?.code ?? detail}),
      reviewReaders: [], resumeAfterAnswer,
      hostKey: {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)}}});
  } catch (failure) {
    const observed = failure as ObservedFailure | undefined;
    // Observe only this fresh fixture's original initializer refusal; no
    // retained input, credential, Store payload or previous state is read.
    t.diagnostic(JSON.stringify({fixture: 'Salesforce Remote Host original initialization',
      code: observed?.code, primaryCode: observed?.primaryFailure?.code,
      primaryStack: observed?.primaryFailure?.stack,
      causeCode: observed?.cause?.code, cleanupPending: observed?.cleanupPending,
      cleanup: observed?.cleanupErrors?.map(({owner, error}) => ({owner, code: error?.code}))}));
    throw failure;
  }
  let dropped = false;
  const server = createServer({key: tlsKey, cert: tlsCertificate}, (request, response) => {
    if (loseResolveReply && !dropped && request.url === '/actql/client/0.1/resolve') {
      // The real handler commits the answer before sending its JSON reply.
      // Drop that response only; the journal operation is not mocked.
      response.end = () => { dropped = true; response.destroy(); return response; };
    }
    return host.handler(request, response);
  });
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  let closed = false, serverClosed = false;
  const close = async () => {
    if (closed) return;
    if (!serverClosed) {
      server.closeAllConnections?.();
      await new Promise<Error | undefined>(resolve => server.close(resolve));
      serverClosed = true;
    }
    const remaining = await host.close();
    effect.close();
    closed = true;
    return remaining;
  };
  installation.onClose(close);
  const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  return {close, as: (token: string) => connect({mode: 'remote', endpoint, token,
    durability: 'durable'})};
}

export const diagnostics: Diagnostic[] = [];
async function waitFor<T>(check: () => T | PromiseLike<T>) {
  for (let attempt = 0; attempt < 600; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  throw new Error(`Timeout ${JSON.stringify(diagnostics.slice(-12))}`);
}

const writesOf = (org: Installation['org']) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const ids = ['a00000000000001', 'a00000000000002'];

// `targets`: the Resources the Program updates, one Effect member each.
async function setup(t: TestContext, {targets = ['Test_Record__c'], org = {}, ...options}:
  Configuration & {targets?: string[]; org?: FixtureOptions['org']} = {}) {
  const configuration = hostConfiguration(options);
  const installation = await installedEffect(t, {
    writes: targets.map(resource => ({resource, kind: 'update',
      fields: ['Name']})),
    org: {writableObjects: ['Other_Record__c'], ...org},
    // The explicit installation publication precedes the operation under
    // test. Its metadata permission is not retained as a target-read grant.
    principalId: owner, accountConfigurationWire: hostConfiguration({...options, read: 'allow'})});
  const directory = await mkdtemp(join(scratch, 'host-'));
  t.after(() => process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'
    ? t.diagnostic(`Retained Salesforce Effect Host fixture: ${directory}`)
    : rm(directory, {recursive: true, force: true}));
  const effect = await installation.load();
  const program = JSON.stringify(effectProgram(Object.fromEntries(
    effect.mappings.map((mapping, index) => [`save_${index}`, {update: {
      target: mapping.target, mapping: mapping.mappingRef,
      from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}])),
  ids.map(id => ({id}))));
  effect.close();
  return {installation, directory, configuration, program};
}

// Submit and wait until the whole Set's commit Checkpoint is held.
async function heldSet(t: TestContext, x: Setup, requestId: string, combinedSite = true,
  observation?: HostOptions['observation']) {
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite, observation});
  const client = await host.as('owner-token');
  const submissionRef = client.newSubmission({nonce: requestId});
  const execution = await client.startSource(x.program, {format: 'json', submissionRef});
  await waitFor(async () => (await execution.status()).status ===
    'waiting_checkpoint');
  const reviewer = await host.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  assert.equal(checkpoint!.kind, 'effect_set');
  await host.close();
  return {execution, checkpoint: checkpoint!, submissionRef};
}

async function answer(t: TestContext, x: Setup, checkpoint: CheckpointSummary,
  decision: ReplyDecision, authorityScopeCid: string, combinedSite = true, observation?: HostOptions['observation']) {
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, resumeAfterAnswer: false, combinedSite, observation});
  const reviewer = await host.as('reviewer-token');
  const answered = await reviewer.resolveCheckpoints([{checkpoint,
    decision}], {signer: {...signer, authorityScopeCid}});
  assert.deepEqual(answered.results.map(item => item.status), ['committed']);
  await host.close();
  return answered.signed;
}

async function approvedSetResumes(t: TestContext, targets: string[], observeHost = false) {
    const x = await setup(t, {targets});
    const root = join(x.directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const events: string[] = [];
    const observation = () => observeHost
      ? (createHostObservationConnection({deliver(record) {events.push(record.event);}}) as HostOptions['observation']) : undefined;
    x.installation.org.setTargetName('observed-before');
    const {execution, checkpoint, submissionRef} = await heldSet(t, x, 'salesforce-set-a', true, observation());
    assert.equal(checkpoint.phase, 'commit');
    // Previewed, read and held: nothing written before approval.
    assert.equal(writesOf(x.installation.org).length, 0);
    const signed = await answer(t, x, checkpoint, 'approved',
      execution.ref.authorityScopeCid, true, observation());
    assert.equal(writesOf(x.installation.org).length, 0);
    const barrier = Promise.withResolvers<void>();
    let dispatchRef: Execution['ref'] | undefined;
    const resumed = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite: true, observation: observation(),
        beforeDispatch(ref) {
          dispatchRef = ref;
          return barrier.promise;
        }});
    try {
      assert.deepEqual(await waitFor(() => dispatchRef), execution.ref);
      assert.equal(writesOf(x.installation.org).length, 0);
    } finally { barrier.resolve(); }
    const client = await resumed.as('owner-token');
    const attached = await client.attach(execution.ref);
    await waitFor(async () => (await attached.status()).status ===
      'succeeded');
    assert.deepEqual(writesOf(x.installation.org).map(item =>
      item.path!.split('/').slice(-2).join('/')).sort(),
    targets.flatMap(resource => ids.map(id => `${resource}/${id}`)).sort());
    assert.deepEqual(await attached.result('answer').all(),
      ids.map(id => ({id})));
    const replayed = await client.startSource(x.program, {format: 'json', submissionRef});
    assert.deepEqual(replayed.ref, execution.ref);
    const repeated = await (await resumed.as('reviewer-token')).resolveCheckpoints(signed);
    assert.deepEqual(repeated.results.map(item => item.status), ['duplicate']);
    assert.equal(writesOf(x.installation.org).length, 2 * targets.length);
    await resumed.close();
    // Another restart: the same published Run, no further write.
    const again = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite: true, observation: observation()});
    const final = await (await again.as('owner-token')).attach(execution.ref);
    assert.equal((await final.status()).status, 'succeeded');
    assert.deepEqual(await final.result('answer').all(), ids.map(id => ({id})));
    assert.equal(writesOf(x.installation.org).length, 2 * targets.length);
    if (observeHost) await waitFor(() => events.includes('segment_ended'));
    await again.close();
    await assertNoLegacyModelDatabases(root);
}

test('an approved Salesforce Effect Set resumes after a restart and publishes once',
  t => approvedSetResumes(t, ['Test_Record__c']));

for (const denied of [false, true]) {
  test(`public HTTPS Effect ${denied ? 'refuses' : 'waits for'} the Host dispatch barrier`, async t => {
    const x = await setup(t, {commit: 'allow'});
    const release = Promise.withResolvers<void>();
    let entered = false;
    let captures = 0;
    let refused: RunReference | undefined;
    const host = await remoteHost(t, x.installation, x.directory, {
      configuration: x.configuration, combinedSite: true,
      async beforeDispatch() {
        entered = true;
        await release.promise;
        if (denied) throw new Error('ExecutionBarrierDenied');
      },
      instrument: {hooks: hooks => ({...hooks, prepareCaptured(facts) {
        captures++;
        return hooks.prepareCaptured(facts);
      }})},
    });
    try {
      const client = await host.as('owner-token');
      const run = await client.startSource(x.program, {format: 'json',
        submissionRef: client.newSubmission({nonce: 'public-effect-host-barrier'})});
      await waitFor(() => entered);
      assert.equal(captures, 0);
      assert.deepEqual(writesOf(x.installation.org), []);
      release.resolve();
      const status = await run.wait({signal: AbortSignal.timeout(10_000)}).catch(async error => {
        t.diagnostic(JSON.stringify({status: (await run.status()).status,
          captures, writes: writesOf(x.installation.org).length}));
        throw error;
      });
      assert.equal(status.status, denied ? 'failed' : 'succeeded');
      assert.equal(captures, denied ? 0 : 1);
      assert.deepEqual(writesOf(x.installation.org).map(item => item.path!.split('/').at(-1)),
        denied ? [] : ids);
      if (!denied) assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
      else refused = run.ref;
    } finally {
      release.resolve();
      await host.close();
    }
    if (refused !== undefined) {
      const reopened = await remoteHost(t, x.installation, x.directory,
        {configuration: x.configuration, combinedSite: true});
      try {
        const saved = await (await reopened.as('owner-token')).attach(refused);
        assert.equal((await saved.status()).status, 'failed');
        assert.deepEqual(writesOf(x.installation.org), []);
      } finally {
        await reopened.close();
      }
    }
  });
}

for (const useDecider of [false, true]) {
test(useDecider ? 'an installed Effect decider permits an exact commit without a Checkpoint'
  : 'an immediate Salesforce Effect permit publishes once without a review', async t => {
  const x = await setup(t, {commit: useDecider ? 'delegate' : 'allow', targets: resources});
  const sourceProfilePaths = await Promise.all([
    unusedNotionFixture(x.directory, 'unused-first'),
    unusedNotionFixture(x.directory, 'unused-second'),
    unusedNotionFixture(x.directory, 'unused-third'),
  ]);
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  const account = JSON.parse(x.configuration) as {
    entries: {entry_id: string; resource: {any_of: string[]}}[];
  };
  const acceptance = account.entries.find(entry => entry.entry_id === 'run-acceptance');
  assert.ok(acceptance);
  acceptance.resource.any_of = ['installed-multi-acquired'];
  let sourceSecretReads = 0;
  const decidedResources: string[] = [];
  const decide: Decide = view => {
    assert.equal(view.boundary, 'effect_commit');
    assert.equal(view.tuple.operation, 'effect');
    decidedResources.push(view.tuple.resource);
    return {decision: 'permit', subject: view.subject, authority: 'reviewer',
      claims: view.requiredClaims};
  };
  const open = () => remoteHost(t, x.installation, x.directory,
    {configuration: canonicalJson(account), combinedSite: true, sourceProfilePaths,
      decisionOptions: useDecider ? {answeringAuthorities: ['reviewer'], decide} : undefined,
      resolveSourceSecret() {
        sourceSecretReads++;
        assert.fail('A source-free Effect must not resolve a Source secret');
      }});
  const host = await open();
  const owner = await host.as('owner-token');
  const submissionRef = owner.newSubmission({nonce: 'salesforce-direct-permit'});
  const run = await owner.startSource(x.program, {format: 'json', submissionRef});
  await waitFor(async () => {
    const {status} = await run.status();
    assert.notEqual(status, 'waiting_checkpoint');
    assert.notEqual(status, 'failed');
    return status === 'succeeded';
  });
  assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
  const sent = () => writesOf(x.installation.org).map(({path, body}) =>
    ({target: path!.split('/').slice(-2).join('/'), body})).sort((a, b) => a.target.localeCompare(b.target));
  const expected = resources.flatMap(resource => ids.map(id =>
    ({target: `${resource}/${id}`, body: JSON.stringify({Name: id})})));
  assert.deepEqual(sent(), expected);
  assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
  await host.close();
  const again = await open();
  const restored = await again.as('owner-token');
  const original = await restored.lookupSubmission(submissionRef);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.submissionRef, submissionRef);
  assert.deepEqual(original.admission.ref, run.ref);
  const saved = await restored.attach(original.admission.ref);
  assert.equal((await saved.status()).status, 'succeeded');
  assert.deepEqual(await saved.result('answer').all(), ids.map(id => ({id})));
  assert.deepEqual(sent(), expected);
  await again.close();
  assert.equal(sourceSecretReads, 0);
  assert.deepEqual(decidedResources.sort(), useDecider ? [...resources].sort() : []);
  await assertNoLegacyModelDatabases(root);
});
}

test('a denied Salesforce Effect remains failed after reopening without retaining inputs', async t => {
  const x = await setup(t, {commit: 'deny', targets: resources});
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  const open = () => remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const host = await open();
  const client = await host.as('owner-token');
  const original = await client.startSource(x.program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'salesforce-direct-denial'})});
  const state = await waitFor(async () => {
    const current = await original.status();
    return current.status === 'failed' ? current : undefined;
  });
  assert.equal(state.result_available, false);
  assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
  assert.deepEqual(writesOf(x.installation.org), []);
  assert.equal((await host.close())?.storeCleanupPending, false);
  assert.deepEqual(await retained(x, {beforeCapture: true}), {holdings: [], objects: []});

  const reopened = await open();
  const same = await (await reopened.as('owner-token')).attach(original.ref);
  assert.deepEqual(same.ref, original.ref);
  assert.equal((await same.status()).status, 'failed');
  assert.deepEqual(writesOf(x.installation.org), []);
  await reopened.close();
  await assertNoLegacyModelDatabases(root);
});

test('terminal Checkpoints retire captured Effect payloads after restart', async t => {
  for (const outcome of ['cancel', 'reject', 'approved-cancel']) {
    await t.test(outcome, async child => {
      const x = await setup(child, {targets: resources});
      const verifyOpens = observeLegacyModelDatabaseOpens(join(x.directory, 'state', 'state', 'client.sqlite3'));
      child.after(verifyOpens);
      const {execution, checkpoint} = await heldSet(child, x, 'effect-retire-' + outcome, true);
      const captured = await retained(x);
      assert.ok(captured.holdings.length > 0);
      assert.ok(captured.objects.length > 0);
      const host = await remoteHost(child, x.installation, x.directory, {
        configuration: x.configuration, resumeAfterAnswer: false, combinedSite: true,
      });
      const run = await (await host.as('owner-token')).attach(execution.ref);
      if (outcome !== 'reject') {
        await waitFor(async () => (await run.status()).control?.physical_stop === 'confirmed');
      }
      if (outcome !== 'cancel') {
        const reviewer = await host.as('reviewer-token');
        const decision = outcome === 'reject' ? 'rejected' : 'approved';
        const answered = await reviewer.resolveCheckpoints([{checkpoint, decision}],
          {signer: {...signer, authorityScopeCid: execution.ref.authorityScopeCid}});
        assert.deepEqual(answered.results.map(item => item.status), ['committed']);
      }
      if (outcome !== 'reject') {
        const cancelled = await run.cancel();
        assert.equal(cancelled.kind, 'accepted');
        assert.equal(cancelled.cancellation.kind, 'accepted');
        assert.deepEqual(cancelled.cancellation.ref, execution.ref);
      }
      await waitFor(async () => ['failed', 'cancelled'].includes((await run.status()).status));
      assert.equal(writesOf(x.installation.org).length, 0);
      await host.close();
      const reopened = await remoteHost(child, x.installation, x.directory, {
        configuration: x.configuration, combinedSite: true,
      });
      const same = await (await reopened.as('owner-token')).attach(execution.ref);
      assert.deepEqual(same.ref, execution.ref);
      assert.ok(['failed', 'cancelled'].includes((await same.status()).status));
      assert.deepEqual(await retained(x), {holdings: [], objects: []});
      assert.equal(writesOf(x.installation.org).length, 0);
      await reopened.close();
    });
  }
});

for (const cancellation of ['run', 'request'] as const) {
  test(`cancel by ${cancellation} stops an immediate Salesforce Effect after its first PATCH`, async t => {
    let loseHeldReply: (() => void) | undefined;
    const x = await setup(t, {commit: 'allow', org: {statefulRecords: true, holdWrites: [1],
      onHeldWrite(sequence, loseReply) {
        assert.equal(sequence, 1);
        loseHeldReply = loseReply;
      }}});
    const open = () => remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite: true});
    const host = await open();
    const client = await host.as('owner-token');
    const run = await client.startSource(x.program, {format: 'json',
      submissionRef: client.newSubmission({nonce: `cancel-direct-salesforce-${cancellation}`})});
    const loseReply = await waitFor(() => loseHeldReply);
    try {
      assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
      if (cancellation === 'run') {
        const receipt = await run.cancel();
        assert.equal(receipt.kind, 'accepted');
        assert.deepEqual(await run.lookupCancellation(receipt.cancellation.cancelRef),
          {kind: 'found', cancellation: receipt.cancellation});
      } else {
        const requestId = submittedRequestId(run);
        const receipt = await client.cancelRequest(requestId);
        assert.equal(receipt.kind, 'accepted');
        assert.deepEqual(receipt.ref, run.ref);
      }
      assert.equal((await run.status()).control?.cancellation_requested, true);
      assert.equal(writesOf(x.installation.org).length, 1);
    } catch (error) {
      const state = await run.status().catch(() => undefined);
      t.diagnostic(JSON.stringify({status: state?.status,
        cancellationRequested: state?.control?.cancellation_requested,
        sends: writesOf(x.installation.org).length}));
      throw error;
    } finally {
      loseReply();
    }
    await waitFor(async () => (await run.status()).status === 'needs_reconciliation');
    await host.close();
    const again = await open();
    const restored = await (await again.as('owner-token')).attach(run.ref);
    const saved = await restored.status();
    assert.equal(saved.control?.cancellation_requested, true);
    assert.equal(saved.status, 'needs_reconciliation');
    assert.equal((await restored.reconcile()).status, 'needs_reconciliation');
    assert.equal(writesOf(x.installation.org).length, 1);
    await again.close();
  });
}

test('an expired Effect Checkpoint retires the captured payload', async t => {
  const x = await setup(t);
  const root = join(x.directory, 'state');
  const verifyOpens = observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3'));
  t.after(verifyOpens);
  const open = () => remoteHost(t, x.installation, x.directory, {
    configuration: x.configuration, combinedSite: true, decisionOptions: {checkpointTtlMs: 1000, leaseMs: 1000},
  });
  const first = await open();
  const client = await first.as('owner-token');
  const run = await client.startSource(x.program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'effect-expiry-retirement'})});
  await waitFor(async () => (await run.status()).status === 'waiting_checkpoint');
  const [checkpoint] = (await (await first.as('reviewer-token')).checkpoints()).items;
  assert.ok(checkpoint);
  assert.equal(checkpoint.kind, 'effect_set');
  assert.ok((await retained(x)).holdings.length > 0);
  assert.equal(writesOf(x.installation.org).length, 0);
  await first.close();

  await new Promise(resolve => setTimeout(resolve, Math.max(0, Date.parse(checkpoint.expiresAt) - Date.now() + 100)));
  const restarted = await open();
  const same = await (await restarted.as('owner-token')).attach(run.ref);
  assert.deepEqual(same.ref, run.ref);
  await waitFor(async () => ['failed', 'cancelled'].includes((await same.status()).status));
  await restarted.close();
  assert.deepEqual(await retained(x), {holdings: [], objects: []});
  assert.equal(writesOf(x.installation.org).length, 0);
  await assertNoLegacyModelDatabases(root);
});

test('an injected Salesforce Effect Site resumes its approved Set through the combined Journal',
  t => approvedSetResumes(t, resources));

test('an observed Salesforce Effect Set resumes its approval through the combined Journal',
  t => approvedSetResumes(t, resources, true));

test('an approved Salesforce Effect retries transient recovery on the same Host without duplicate writes',
  async t => {
    const x = await setup(t);
    const {execution, checkpoint} = await heldSet(t, x, 'effect-recovery-retry', true);
    await answer(t, x, checkpoint, 'approved', execution.ref.authorityScopeCid, true);
    assert.equal(writesOf(x.installation.org).length, 0);

    const {holdings} = await retained(x);
    const catalog = join(x.directory, 'state', 'publication', 'physical-holdings');
    const captureHoldings = [];
    for (const name of holdings) {
      const pathname = join(catalog, name);
      if (JSON.parse(await readFile(pathname, 'utf8')).namespace === 'publication-private') {
        captureHoldings.push(pathname);
      }
    }
    assert.equal(captureHoldings.length, 1);
    const [captureHolding] = captureHoldings;
    const open = fsPromises.open;
    let captureReads = 0;
    const mockedOpen = t.mock.method(fsPromises, 'open', async function (...args: Parameters<typeof open>) {
      if (args[0] === captureHolding && ++captureReads === 1) {
        assert.equal(writesOf(x.installation.org).length, 0);
        throw Object.assign(new Error('Temporary capture read failure'), {code: 'EIO'});
      }
      return open(...args);
    });
    syncBuiltinESMExports();
    t.after(() => { mockedOpen.mock.restore(); syncBuiltinESMExports(); });

    let preparations = 0;
    let originalCleanupAcknowledgments = 0;
    const instrumentation: RemoteOptions = {configuration: x.configuration, decisionOptions: {leaseMs: 1000}, combinedSite: true,
      instrument: {hooks: hooks => ({
        ...hooks,
        leaseMs: 1000,
        prepareCaptured() {return assert.fail('cold recovery cannot recapture the Run');},
        async prepareJournalRecovery(facts) {
          preparations++;
          assert.equal(writesOf(x.installation.org).length, 0);
          if (preparations === 1) {
            type Recovery = NonNullable<Parameters<typeof createInstalledEffectSite>[0]['prepareJournalRecovery']>;
            const {retainRecoveryOwner} = facts as Parameters<Recovery>[0];
            await hooks.prepareJournalRecovery({...facts, retainRecoveryOwner(owner: Parameters<typeof retainRecoveryOwner>[0]) {
              retainRecoveryOwner({...owner, async cleanup() {
                const released = await owner.cleanup();
                if (released === true) originalCleanupAcknowledgments++;
                return released;
              }});
            }});
            throw new Error('TemporaryProviderPreparationFailure');
          }
          assert.equal(originalCleanupAcknowledgments, 1);
          return hooks.prepareJournalRecovery(facts);
        },
      })}};
    const host = await remoteHost(t, x.installation, x.directory, instrumentation);
    const original = await (await host.as('owner-token')).attach(execution.ref);
    const completed = await waitFor(async () => {
      const state = await original.status();
      return state.status === 'succeeded' ? state : undefined;
    });
    assert.deepEqual(original.ref, execution.ref);
    assert.equal(completed.run_id, (checkpoint.subject as RunCheckpointSubject).runId);
    assert.equal(preparations, 2);
    assert.ok(captureReads >= 2);
    assert.equal(originalCleanupAcknowledgments, 1);
    assert.deepEqual(writesOf(x.installation.org).map(item =>
      [item.method, item.path!.split('/').slice(-2).join('/')]), ids.map(id => ['PATCH', 'Test_Record__c/' + id]));
    await host.close();

    const reopened = await remoteHost(t, x.installation, x.directory, instrumentation);
    const retainedRun = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.equal((await retainedRun.status()).status, 'succeeded');
    assert.equal((await retainedRun.status()).run_id, completed.run_id);
    assert.equal(preparations, 2);
    assert.ok(captureReads >= 2);
    assert.equal(originalCleanupAcknowledgments, 1);
    assert.equal(writesOf(x.installation.org).length, 2);
    await reopened.close();
  });

for (const reopen of [false, true]) {
  test(`an approved Salesforce Effect can be cancelled without a write ${reopen ? 'across a Host restart' : 'on the same Host'}`,
    async t => {
      const x = await setup(t);
      const root = join(x.directory, 'state');
      t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
      const open = () => remoteHost(t, x.installation, x.directory, {
        configuration: x.configuration, combinedSite: true, resumeAfterAnswer: false,
      });
      let host = await open();
      const client = await host.as('owner-token');
      let run = await client.startSource(x.program, {format: 'json',
        submissionRef: client.newSubmission({nonce: 'cancel-approved-effect'})});
      const ref = run.ref;
      await waitFor(async () => (await run.status()).status === 'waiting_checkpoint');
      const reviewer = await host.as('reviewer-token');
      const [checkpoint] = (await reviewer.checkpoints()).items;
      assert.equal(checkpoint?.kind, 'effect_set');
      const approval = await reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {...signer, authorityScopeCid: ref.authorityScopeCid}});
      assert.deepEqual(approval.results.map(item => item.status), ['committed']);

      const receipt = await run.cancel();
      assert.equal(receipt.kind, 'accepted');
      assert.equal(receipt.cancellation.kind, 'accepted');
      assert.deepEqual(receipt.cancellation.ref, ref);
      if (reopen) {
        await host.close();
        host = await open();
        run = await (await host.as('owner-token')).attach(ref);
        assert.deepEqual(run.ref, ref);
      }

      let status: string | undefined;
      try {
        await waitFor(async () => {
          status = (await run.status()).status;
          assert.ok(!['succeeded', 'failed', 'needs_reconciliation'].includes(status),
            `Expected cancellation, got ${status}`);
          return status === 'cancelled';
        });
        await host.close();
      } finally {
        const writes = writesOf(x.installation.org).length;
        t.diagnostic(JSON.stringify({cancellation: receipt.kind, reopen, status, writes}));
        assert.equal(writes, 0);
      }
      await assertNoLegacyModelDatabases(root);
    });
}

test('the same two-Resource Set in the other member order writes each once',
  t => approvedSetResumes(t, [...resources].reverse()));

test('a rejected row halts only its member after a combined Host restart', async t => {
  const x = await setup(t, {targets: resources, org: {rejectWrites: [1]}});
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  const {execution, checkpoint} = await heldSet(t, x, 'independent-member-halt', true);
  assert.ok((await retained(x)).holdings.length > 0);
  assert.deepEqual(writesOf(x.installation.org), []);
  await answer(t, x, checkpoint, 'approved', execution.ref.authorityScopeCid, true);
  assert.deepEqual(writesOf(x.installation.org), []);

  const open = () => remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const resumed = await open();
  const run = await (await resumed.as('owner-token')).attach(execution.ref);
  assert.deepEqual(run.ref, execution.ref);
  const state = await waitFor(async () => {
    const value = await run.status();
    return value.status === 'failed' ? value : undefined;
  });
  assert.equal(state.result_available, false);
  const sent = () => writesOf(x.installation.org).map(({path, body}) => {
    const [resource, id] = path!.split('/').slice(-2);
    return {resource, id, name: JSON.parse(body!).Name};
  });
  const sentBeforeReopen = sent();
  const [rejected, ...completedRows] = sentBeforeReopen;
  assert.ok(rejected);
  const otherResource = resources.find(resource => resource !== rejected.resource);
  assert.ok(rejected.resource && resources.includes(rejected.resource) && otherResource);
  assert.deepEqual(rejected, {resource: rejected.resource, id: ids[0], name: ids[0]});
  assert.deepEqual(completedRows, ids.map(id => ({resource: otherResource, id, name: id})));
  const closed = await resumed.close();
  assert.ok(closed);
  assert.equal(closed.storeCleanupPending, false);
  assert.deepEqual(await retained(x), {holdings: [], objects: []});

  const reopened = await open();
  const same = await (await reopened.as('owner-token')).attach(execution.ref);
  assert.deepEqual(same.ref, execution.ref);
  assert.equal((await same.status()).status, 'failed');
  assert.deepEqual(sent(), sentBeforeReopen);
  await reopened.close();
  await assertNoLegacyModelDatabases(root);
});

test('target reads wait for both exact approvals before Preview and survive every Host restart', async t => {
  const x = await setup(t, {targets: resources, read: 'delegate'});
  t.after(observeLegacyModelDatabaseOpens(join(x.directory, 'state', 'state', 'client.sqlite3')));
  const before = x.installation.org.seen.length;
  let host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  let client = await host.as('owner-token');
  let run = await client.startSource(x.program, {format: 'json', submissionRef: client.newSubmission({nonce: 'target-reads-before-preview'})});
  const ref = run.ref;
  for (let index = 0; index < 2; index++) {
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    const reviewer = await host.as('reviewer-token');
    const checkpoints = (await reviewer.checkpoints()).items;
    const checkpoint = checkpoints.find(item => item.kind === 'read_access');
    assert.ok(checkpoint, JSON.stringify(checkpoints));
    assert.equal(checkpoint.requiredArtifact.type, 'read_scope');
    assert.match(checkpoint.checkpointId, new RegExp(`-target-${index}$`));
    assert.deepEqual(run.ref, ref);
    assert.equal(x.installation.org.seen.length, before,
      'no provider read, metadata describe or write may precede every target approval');
    assert.equal(writesOf(x.installation.org).length, 0);
    await host.close();
    await answer(t, x, checkpoint, 'approved', ref.authorityScopeCid, true);
    host = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite: true});
    client = await host.as('owner-token');
    run = await client.attach(ref);
  }
  await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
  const checkpoint = (await (await host.as('reviewer-token')).checkpoints()).items
    .find(item => item.kind === 'effect_set');
  assert.ok(checkpoint, 'read approvals are not Effect-commit approval');
  assert.equal(writesOf(x.installation.org).length, 0);
  assert.ok(x.installation.org.seen.length > before);
  const targetReads = () => x.installation.org.seen.slice(before).filter(item =>
    item.method === 'GET' && /\/sobjects\/[^/]+\/[^/]+$/u.test(item.path!) &&
    !item.path!.endsWith('/describe')).length;
  assert.equal(targetReads(), 8);
  await host.close();
  await answer(t, x, checkpoint, 'approved', ref.authorityScopeCid, true);
  host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  run = await (await host.as('owner-token')).attach(ref);
  await waitFor(async () => (await run.status()).status === 'succeeded');
  assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
  assert.deepEqual((await run.result('answer').describe()).columns,
    [{name: 'id', contract: {type: 'string', nullable: false}}]);
  assert.equal(targetReads(), 12);
  assert.deepEqual(writesOf(x.installation.org).map(item =>
    item.path!.split('/').slice(-2).join('/')).sort(),
  resources.flatMap(resource => ids.map(id => `${resource}/${id}`)).sort());
  await host.close();
  const readsAndWrites = x.installation.org.seen.length;
  host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  run = await (await host.as('owner-token')).attach(ref);
  assert.equal((await run.status()).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
  assert.equal(x.installation.org.seen.length, readsAndWrites);
  await host.close();
});

test('a rejected Salesforce Effect Set writes nothing', async t => {
  const x = await setup(t);
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  const {execution, checkpoint} = await heldSet(t, x, 'salesforce-set-b', true);
  await answer(t, x, checkpoint, 'rejected', execution.ref.authorityScopeCid, true);
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  await waitFor(async () => ['failed', 'cancelled'].includes(
    (await attached.status()).status));
  assert.equal(writesOf(x.installation.org).length, 0);
  await host.close();
  await assertNoLegacyModelDatabases(root);
});

for (const outcome of ['rejected', 'current-denial'] as const) {
  test(`a target read ${outcome} leaves no provider I/O or retained capture on the combined Host`, async t => {
    const x = await setup(t, {targets: resources, read: 'delegate'});
    const root = join(x.directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const before = x.installation.org.seen.length;
    let host = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite: true});
    const client = await host.as('owner-token');
    const run = await client.startSource(x.program,
      {format: 'json', submissionRef: client.newSubmission({nonce: 'target-refusal-' + outcome})});
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    const checkpoint = (await (await host.as('reviewer-token')).checkpoints()).items[0];
    assert.equal(checkpoint!.kind, 'read_access');
    await host.close();
    await answer(t, x, checkpoint, outcome === 'rejected' ? 'rejected' : 'approved',
      run.ref.authorityScopeCid, true);
    const configuration = outcome === 'rejected' ? x.configuration : hostConfiguration({read: 'deny'});
    host = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite: true});
    const attached = await (await host.as('owner-token')).attach(run.ref);
    const expected = outcome === 'rejected' ? 'cancelled' : 'failed';
    await waitFor(async () => (await attached.status()).status === expected);
    const state = await attached.status();
    if (outcome === 'current-denial') {
      assert.deepEqual(state.terminal_error, {
        code: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
        message: 'Resume revalidation failed; the continuation was not dispatched.',
      });
      assert.equal(state.result_available, false);
    }
    assert.equal(x.installation.org.seen.length, before);
    assert.equal(writesOf(x.installation.org).length, 0);
    const remaining = await host.close();
    assert.equal(remaining!.storeCleanupPending, false);
    assert.deepEqual(remaining!.pendingRetention, []);
    const journal = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const captures = journal.prepare(`SELECT namespace FROM actql_records
        WHERE namespace IN ('effect_capture_custody', 'effect_source_custody', 'publication_payload')`).all();
      assert.deepEqual(captures, []);
      // Review and continuation metadata reserves space independently of any capture.
      const reserved = journal.prepare(`SELECT count(*) AS count FROM actql_capacity
        WHERE namespace = 'publication_payload' AND reservation_key NOT IN (?, ?)`)
        .get(`effect-review:${checkpoint!.checkpointCid}`, `effect-continuation:${checkpoint!.checkpointCid}`);
      assert.equal(reserved?.count, 0);
    } finally {journal.close();}
    const files = await readdir(join(root, 'results')).catch((error: NodeJS.ErrnoException) => {
      if (error.code !== 'ENOENT') throw error;
      return [];
    });
    assert.deepEqual(files.filter(name => /^(?:alloc|payload)-/u.test(name)), []);
    assert.deepEqual(await retained(x, {beforeCapture: true}), {holdings: [], objects: []});
    const cold = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite: true});
    const restored = await (await cold.as('owner-token')).attach(run.ref);
    const saved = await restored.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(saved.run_id, state.run_id);
    assert.equal(saved.status, expected);
    assert.deepEqual(saved.terminal_error, state.terminal_error);
    assert.equal(x.installation.org.seen.length, before);
    await cold.close();
    await assertNoLegacyModelDatabases(root);
  });
}

for (const resumedDecision of ['permit', 'reject', 'defer']) {
  test(`immediate target permits are freshly decided as ${resumedDecision} after deferred commit`, async t => {
    const x = await setup(t, {targets: resources, read: 'delegate'});
    let readDecisions = 0;
    let readAnswer = 'permit';
    const decide: Decide = view => {
      if (view.boundary === 'acquisition') readDecisions++;
      return {decision: view.boundary === 'acquisition' ? readAnswer : 'defer',
        subject: view.subject, authority: 'reviewer', claims: view.requiredClaims};
    };
    let host = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, decide});
    const client = await host.as('owner-token');
    const run = await client.startSource(x.program,
      {format: 'json', submissionRef: client.newSubmission({nonce: 'immediate-read-' + resumedDecision})});
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    const [checkpoint] = (await (await host.as('reviewer-token')).checkpoints()).items;
    assert.equal(checkpoint!.kind, 'effect_set', 'an immediate permit does not create a read Checkpoint');
    assert.equal(readDecisions, 2);
    assert.equal(writesOf(x.installation.org).length, 0);
    await host.close();
    await answer(t, x, checkpoint, 'approved', run.ref.authorityScopeCid);
    readAnswer = resumedDecision;
    host = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, decide});
    const attached = await (await host.as('owner-token')).attach(run.ref);
    const expected = resumedDecision === 'permit' ? 'succeeded' : 'failed';
    await waitFor(async () => (await attached.status()).status === expected);
    assert.equal(readDecisions, resumedDecision === 'permit' ? 4 : 3);
    assert.equal(writesOf(x.installation.org).length, resumedDecision === 'permit' ? 4 : 0);
    if (resumedDecision === 'permit') {
      assert.deepEqual(await attached.result('answer').all(), ids.map(id => ({id})));
    }
    const remaining = await host.close();
    assert.equal(remaining!.storeCleanupPending, false);
    assert.deepEqual(remaining!.pendingRetention, []);
    if (resumedDecision !== 'permit') {
      assert.deepEqual(await retained(x), {holdings: [], objects: []});
    }
  });
}

test('the credential Site independently refuses a foreign target binding before granting anything', async t => {
  const installation = await installedEffect(t, {writes: [{resource: 'Test_Record__c',
    kind: 'update', fields: ['Name']}]});
  const authorization = await installSalesforceAuthorization({
    accountConfiguration: installation.profile.accountConfigurationWire,
    principalId: 'principal-a', root: installation.root});
  const site = await loadInstalledSalesforceSite(installation.profile.siteProfilePath, {
    commonMoon: moon, salesforceMoon, authorization,
    runtimeBundleCid: installation.options.runtimeBundleCid,
    resolveSecret: async () => 'test-only-secret'});
  installation.onClose(() => site.close());
  const before = installation.org.seen.length;
  const tuple = {connection: site.connection, resource: 'Test_Record__c', operation: 'read'};
  let fences = 0;
  const decisionFor = (binding: TargetParameters[1]) => recordCheckpointApproval(Object.freeze({
    action: 'dispatch', basis: 'resumed_approval', boundary: 'acquisition', tuple}), {
    kind: 'effect_target', principalId: 'principal-a',
    configurationCid: site.authorization.configurationCid, contextCid: site.context.contextCid,
    readTuple: tuple, physicalBindings: [binding],
    assertCurrent() { fences++; }, enter() { assert.fail('Admission alone must not start I/O'); },
  }) as unknown as TargetParameters[0];
  const bindingFor = (actual: Parameters<typeof installedSalesforceSiteBinding>[0]) => ({version: 'actql-installed-salesforce-effect-target-read/0.1',
    resource: 'Test_Record__c', site_binding_cid:
      installedSalesforceSiteBinding(actual, 'fixture').bindingCid});
  for (const change of [{siteGeneration: site.siteGeneration + 1},
    {instanceOrigin: 'https://other.invalid'}, {connectionRevision: 'another-revision'}]) {
    const binding = bindingFor({...site, ...change});
    assert.throws(() => site.admitCheckpointEffectTargetRead(decisionFor(binding), binding),
      {code: 'SalesforceEffectTargetReadApprovalNotAdmitted'});
  }
  const original = 'e\u0301\r\n' + JSON.stringify({nested: 'e\u0301'});
  const exact = {...bindingFor(site), opaque: {text: original}};
  for (const text of [original.normalize('NFC'), original.replace(/\r\n?/gu, '\n')]) {
    const changed = {...exact, opaque: {text}};
    assert.throws(() => site.admitCheckpointEffectTargetRead(decisionFor(exact), changed),
      {code: 'SalesforceEffectTargetReadApprovalNotAdmitted'});
  }
  assert.equal(fences, 0);
  const binding = bindingFor(site);
  const approved = site.admitCheckpointEffectTargetRead(decisionFor(binding), binding);
  assert.equal(approved.kind, 'effect_target');
  assert.equal(fences, 1);
  for (const operation of ['salesforce:query:read', 'salesforce:record:update']) {
    assert.throws(() => site.issueGrant({operation, decision: approved,
      resource: 'Test_Record__c', subjectCid: 'sha256:' + '1'.repeat(64)} as Parameters<Site['issueGrant']>[0]),
    {code: 'SalesforceCredentialGrantNotAuthorized'});
  }
  assert.equal(installation.org.seen.length, before);
});

test('a combined target approval can be replayed and the next read cancelled after restart', async t => {
  const x = await setup(t, {targets: resources, read: 'delegate'});
  const before = x.installation.org.seen.length;
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  const options = {configuration: x.configuration, combinedSite: true};
  let host = await remoteHost(t, x.installation, x.directory,
    {...options, resumeAfterAnswer: false, loseResolveReply: true});
  const client = await host.as('owner-token');
  const execution = await client.startSource(x.program,
    {format: 'json', submissionRef: client.newSubmission({nonce: 'target-answer-response-loss'})});
  await waitFor(async () => (await execution.status()).status === 'waiting_checkpoint');
  let reviewer = await host.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  assert.equal(checkpoint!.kind, 'read_access');
  let lost: LostResolution | undefined;
  try {
    await reviewer.resolveCheckpoints([{checkpoint: checkpoint!, decision: 'approved'}],
      {signer: {...signer, authorityScopeCid: execution.ref.authorityScopeCid}});
  } catch (error) { lost = error as LostResolution;}
  assert.equal(lost?.code, 'ResolutionUnknown');
  assert.equal(lost!.signed.length, 1);
  assert.equal(x.installation.org.seen.length, before);
  await host.close();
  host = await remoteHost(t, x.installation, x.directory, options);
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  await waitFor(async () => (await attached.status()).status === 'waiting_checkpoint');
  reviewer = await host.as('reviewer-token');
  const retried = await reviewer.resolveCheckpoints(lost!.signed);
  assert.equal(retried.results[0]!.status, 'duplicate');
  assert.deepEqual(retried.signed, lost!.signed);
  const [second] = (await reviewer.checkpoints()).items;
  assert.equal(second!.kind, 'read_access');
  assert.notEqual(second!.checkpointCid, checkpoint!.checkpointCid);
  assert.equal((second!.subject as RunCheckpointSubject).runId, (checkpoint!.subject as RunCheckpointSubject).runId);
  assert.equal(x.installation.org.seen.length, before);
  await attached.cancel();
  await waitFor(async () => (await attached.status()).status === 'cancelled');
  assert.equal(x.installation.org.seen.length, before);
  await host.close();
  host = await remoteHost(t, x.installation, x.directory, options);
  const reopened = await (await host.as('owner-token')).attach(execution.ref);
  assert.deepEqual(reopened.ref, execution.ref);
  assert.equal((await reopened.status()).status, 'cancelled');
  assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
  assert.equal(x.installation.org.seen.length, before);
  await host.close();
  await assertNoLegacyModelDatabases(root);
});

// Approved, then changed before the restarted Host resumes: nothing is sent.
for (const [label, change] of [
  ['the commit permission is revoked', (x: Setup) => ({
    configuration: hostConfiguration({denied: ['Test_Record__c']})})],
  ['the target record changed', (x: Setup) => {
    x.installation.org.setTargetName('changed-after-approval');
    return {};
  }],
] as const) {
  test(`an approved Set is not written when ${label}`, async t => {
    const x = await setup(t);
    t.after(observeLegacyModelDatabaseOpens(join(x.directory, 'state', 'state', 'client.sqlite3')));
    x.installation.org.setTargetName('observed-before');
    const {execution, checkpoint} = await heldSet(t, x, 'salesforce-set-c', true);
    await answer(t, x, checkpoint, 'approved',
      execution.ref.authorityScopeCid, true);
    const {configuration = x.configuration} = change(x) as {configuration?: string};
    const host = await remoteHost(t, x.installation, x.directory,
      {configuration, combinedSite: true});
    const attached = await (await host.as('owner-token'))
      .attach(execution.ref);
    // A definitive pre-send refusal terminates the same Run. A Store or
    // provider observation failure remains retryable and cannot use this path.
    const state = await waitFor(async () => {
      const current = await attached.status();
      return current.status === 'failed' ? current : undefined;
    });
    assert.equal(state.status, 'failed');
    assert.equal(writesOf(x.installation.org).length, 0);
    await host.close();
    const publication = join(x.directory, 'state', 'publication');
    assert.deepEqual(await readdir(join(publication, 'physical-holdings')),
      []);
    assert.deepEqual(await readdir(join(publication, 'objects')), []);
  });
}

// What a closed Host still holds of an unpublished capture.
async function retained(x: Setup, {beforeCapture = false} = {}) {
  const publication = join(x.directory, 'state', 'publication');
  async function entries(directory: string) {
    try {return await readdir(join(publication, directory));}
    catch (error) {
      if (beforeCapture && (error as NodeJS.ErrnoException).code === 'ENOENT') return [];
      throw error;
    }
  }
  return {holdings: await entries('physical-holdings'), objects: await entries('objects')};
}

// A two-Resource Set, two rows each, approved and then changed only for the
// later Resource before the restarted Host resumes. Both member orders are
// run, so the first tuple is not special. Nothing of the Set is written, the
// same Run fails, and its capture and source holdings are retired.
for (const order of [resources, [...resources].reverse()]) {
  const later = order[1]!;
  for (const [label, change] of [
    [`${later}'s commit permission is revoked`, () => ({
      configuration: hostConfiguration({denied: [later]})})],
    [`${later}'s target record changed`, (x: Setup) => {
      x.installation.org.setTargetName('changed-after-approval', later);
      return {};
    }],
  ] as const) {
    test(`an approved two-Resource Set (${order.join(', ')}) writes nothing when ${label}`,
      async t => {
        const x = await setup(t, {targets: order});
        t.after(observeLegacyModelDatabaseOpens(join(x.directory, 'state', 'state', 'client.sqlite3')));
        x.installation.org.setTargetName('observed-before');
        const {execution, checkpoint} = await heldSet(t, x,
          'salesforce-two-resource-refusal', true);
        await answer(t, x, checkpoint, 'approved',
          execution.ref.authorityScopeCid, true);
        const {configuration = x.configuration} = change(x) as {configuration?: string};
        const host = await remoteHost(t, x.installation, x.directory,
          {configuration, combinedSite: true});
        const attached = await (await host.as('owner-token'))
          .attach(execution.ref);
        const state = await waitFor(async () => {
          const current = await attached.status();
          return ['failed', 'succeeded', 'needs_reconciliation']
            .includes(current.status) ? current : undefined;
        });
        assert.equal(state.status, 'failed');
        assert.equal(writesOf(x.installation.org).length, 0);
        const remaining = await host.close();
        assert.equal(remaining!.storeCleanupPending, false);
        assert.deepEqual(remaining!.pendingRetention, []);
        assert.deepEqual(await retained(x), {holdings: [], objects: []});
      });
  }
}

for (const changed of ['Mapping', 'Site generation', 'runtime'] as const) {
  test(`a cold approved two-Resource Set refuses a changed ${changed} before provider I/O`, async t => {
    const x = await setup(t, {targets: resources});
    const root = join(x.directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const {execution, checkpoint} = await heldSet(t, x, 'salesforce-cold-installation', true);
    await answer(t, x, checkpoint, 'approved', execution.ref.authorityScopeCid, true);
    assert.equal(writesOf(x.installation.org).length, 0);

    const {installation} = x;
    const writes = changed === 'Mapping' ? resources.map((resource, index) => ({
      resource, kind: 'update', fields: index === 1 ? ['Name', 'External_Key__c'] : ['Name'],
    })) : undefined;
    if (writes !== undefined) await installation.publish({writes});
    if (changed === 'Site generation') {
      await installation.writeSite({...installation.siteDocument, siteGeneration: 2});
      await installation.publish();
    }
    const selected = {...installation, load(
        profile: Parameters<Installation['load']>[0],
        options: Parameters<Installation['load']>[1],
    ) {
      return installation.load({...profile, ...(writes === undefined ? {} : {writes})},
        {...options, ...(changed === 'runtime' ? {runtimeBundleCid: `sha256:${'c'.repeat(64)}`} : {})});
    }};
    const originalDiagnosticCount = diagnostics.length;
    const providerRequests = installation.org.seen.length;
    const host = await remoteHost(t, selected, x.directory, {configuration: x.configuration, combinedSite: true});
    const attached = await (await host.as('owner-token')).attach(execution.ref);
    const wait = attached.wait({signal: AbortSignal.timeout(12_000)});
    if (changed === 'Mapping') {
      assert.equal((await wait).status, 'failed');
    } else {
      await assert.rejects(wait, {code: 'ClientHostFailure', status: 500});
      const reason = changed === 'runtime' ? 'InstalledRowEffectInstallationChanged' : 'MoonBitHostFailure';
      assert.ok(diagnostics.slice(originalDiagnosticCount).some(
        ({name, detail}) => name === 'dispatch_failed' && detail === reason));
    }
    const state = await attached.status();
    assert.deepEqual(attached.ref, execution.ref);
    assert.equal(state.run_id, (checkpoint.subject as RunCheckpointSubject).runId);
    assert.equal(state.result_available, false);
    assert.equal(installation.org.seen.length, providerRequests);
    assert.equal(writesOf(installation.org).length, 0);
    await host.close();
    await assertNoLegacyModelDatabases(root);
  });
}

test('out-of-order Catalog refreshes preserve the exact dispatch original and frontier', async t => {
  const x = await setup(t, {commit: 'allow'});
  const rechecks: unknown[] = [];
  const firstEntered = Promise.withResolvers<void>();
  const firstReleased = Promise.withResolvers<void>();
  t.after(() => firstReleased.resolve());
  let blockNextResolution = false;
  let resolutions = 0;
  let checkedDispatch = false;
  let dispatchCatalog: unknown;
  const resolveSecret = x.installation.options.resolveSecret;
  const loadOptions: NonNullable<RemoteOptions['loadOptions']> = {
    salesforceMoon: Object.freeze({...salesforceMoon,
      salesforceRecheckSingleWriteRequest(request: unknown, observation: unknown) {
        rechecks.push(observation);
        return salesforceMoon.salesforceRecheckSingleWriteRequest(request, observation);
      }}),
    async resolveSecret(...args) {
      resolutions++;
      if (blockNextResolution) {
        blockNextResolution = false;
        firstEntered.resolve();
        await firstReleased.promise;
      }
      return Reflect.apply(resolveSecret, x.installation.options, args);
    },
  };
  const host = await remoteHost(t, x.installation, x.directory, {
    configuration: x.configuration, loadOptions, instrument: {hooks: hooks => ({
      ...hooks,
      async prepareCaptured(facts) {
        const stage = await hooks.prepareCaptured(facts);
        assert.ok(stage?.prepareDirectDispatch && stage.apply.refreshPreflight);
        const refresh = stage.apply.refreshPreflight;
        const prepare = stage.prepareDirectDispatch;
        return {...stage, apply: {...stage.apply, async refreshPreflight(input) {
          rechecks.length = 0;
          blockNextResolution = true;
          const first = Promise.allSettled([refresh(input)]);
          try {
            await firstEntered.promise;
            const second = await refresh(input);
            assert.ok(second);
            dispatchCatalog = rechecks.at(-1);
            assert.ok(dispatchCatalog);
            assert.equal(writesOf(x.installation.org).length, 0);
            rechecks.length = 0;
            firstReleased.resolve();
            const [completed] = await first;
            assert.equal(completed.status, 'fulfilled');
            const original = completed.value;
            assert.ok(original);
            const laterCatalog = rechecks.at(-1);
            assert.ok(laterCatalog);
            assert.notEqual(laterCatalog, dispatchCatalog);
            assert.deepEqual(original.capabilities, second.capabilities);
            rechecks.length = 0;
            return second;
          } finally {
            firstReleased.resolve();
            await first;
          }
        }}, prepareDirectDispatch(binding) {
          const dispatch = prepare(binding);
          return callback => {
            const run = dispatch(callback);
            return async row => {
              if (!checkedDispatch) {
                const before = {requests: x.installation.org.seen.length, resolutions};
                await assert.rejects(run({...row, currentPreflight: {...row.currentPreflight}}),
                  {code: 'InvalidInstalledRowEffectRoute'});
                await assert.rejects(run({...row, claim: {...row.claim, key: {}}}),
                  {code: 'InvalidInstalledRowEffectDispatch'});
                assert.deepEqual({requests: x.installation.org.seen.length, resolutions}, before);
                checkedDispatch = true;
              }
              return run(row);
            };
          };
        }};
      },
    })},
  });
  const client = await host.as('owner-token');
  const run = await client.startSource(x.program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'original-refresh-and-frontier'})});
  assert.equal((await run.wait({until: new Date(Date.now() + 15_000).toISOString()})).status, 'succeeded');
  assert.equal(checkedDispatch, true);
  assert.equal(writesOf(x.installation.org).length, ids.length);
  assert.ok(rechecks.length >= ids.length);
  assert.ok(rechecks.every(observation => observation === dispatchCatalog));
});

type IssuedCommitDecisions = readonly Awaited<ReturnType<typeof requireAuthorizedDispatch>>[];
const substitutedCommits: [string, (current: IssuedCommitDecisions,
  foreign: IssuedCommitDecisions) => IssuedCommitDecisions, string][] = [
  ['missing tuple', current => current.slice(0, 1), 'InstalledRowEffectCommitNotAuthorized'],
  ['another tuple reused', current => [current[0]!, current[0]!], 'InstalledRowEffectCommitNotAuthorized'],
  ['another Set', (_current, foreign) => foreign, 'InstalledRowEffectCommitNotAuthorized'],
  ['copied decisions', current => current.map(decision => ({...decision})), 'SalesforceCredentialGrantNotAuthorized'],
];

for (const [label, substitute, reason] of substitutedCommits) {
  test(`the combined Effect dispatcher refuses ${label} before sending`, async t => {
    const x = await setup(t, {targets: resources, commit: 'allow'});
    const root = join(x.directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const gate = await createLocalAuthorizationGate({accountConfiguration: x.configuration, principal: owner});
    t.after(() => {gate.close();});
    let exercised = false;
    const host = await remoteHost(t, x.installation, x.directory, {configuration: x.configuration,
      combinedSite: true, instrument: {hooks: hooks => ({...hooks, async prepareCaptured(facts) {
        const stage = await hooks.prepareCaptured(facts);
        assert.ok(stage && 'captureWire' in stage && stage.prepareDirectDispatch !== undefined);
        const subjectCid = stage.apply.moon.clientProgramEffectApplySubjectCid(stage.apply.capturedInputs);
        assert.ok(typeof subjectCid === 'string');
        const prepare = stage.prepareDirectDispatch;
        const decisions = (subjectCid: string) => Promise.all(stage.scopes.map(scope =>
          gate.authorize('effect_commit', {...scope, operation: 'effect'}, {subjectCid})));
        const current = await decisions(subjectCid);
        const foreign = await decisions(`sha256:${'9'.repeat(64)}`);
        assert.deepEqual(current.map(decision => decision.action), ['dispatch', 'dispatch']);
        assert.deepEqual(foreign.map(decision => decision.action), ['dispatch', 'dispatch']);
        return {...stage, prepareDirectDispatch(binding: Parameters<typeof prepare>[0]) {
          // The original decisions pass. Present the substitute before the
          // direct dispatch can reserve a write.
          prepare({...binding, decisions: current});
          exercised = true;
          return prepare({...binding, decisions: substitute(current, foreign)});
        }};
      }})}});
    const client = await host.as('owner-token');
    const before = diagnostics.length;
    const run = await client.startSource(x.program, {format: 'json',
      submissionRef: client.newSubmission({nonce: `invalid-commit-${label.replaceAll(' ', '-')}`})});
    await assert.rejects(run.wait({signal: AbortSignal.timeout(12_000)}), {code: 'ClientHostFailure', status: 500});
    assert.ok(exercised);
    assert.ok(diagnostics.slice(before).some(({name, detail}) => name === 'dispatch_failed' && detail === reason));
    assert.equal(writesOf(x.installation.org).length, 0);
    await host.close();
    await assertNoLegacyModelDatabases(root);
  });
}

for (const {boundary, targets, subject} of [
  {boundary: 'read', targets: undefined, subject: 'Effect'},
  {boundary: 'commit', targets: undefined, subject: 'Effect'},
  {boundary: 'commit', targets: resources, subject: 'two-target Effect Set'},
] as const) {
  test(`a cold HTTPS ${subject} fails without provider I/O when ${boundary} is revoked before any send`,
    async t => {
      const x = await setup(t, {targets});
      const combinedSite = true;
      const {execution, checkpoint} = await heldSet(t, x, 'prepared-effect-refused', combinedSite);
      await answer(t, x, checkpoint, 'approved', execution.ref.authorityScopeCid, combinedSite);
      const ledger = () => {
        const db = new DatabaseSync(join(x.directory, 'state', 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const read = db.prepare('SELECT body FROM actql_records WHERE namespace = ?');
          const states = read.all('client_effect_ledger_entries').map(({body}) =>
            JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).state);
          return {states, rowReceipts: read.all('client_effect_row_receipt').length};
        } finally {db.close();}
      };
      const unsent = {states: Array.from({length: (targets?.length ?? 1) * ids.length}, () => 'prepared'), rowReceipts: 0};
      assert.deepEqual(ledger(), unsent);
      assert.equal(writesOf(x.installation.org).length, 0);
      assert((await retained(x)).holdings.length > 0);
      const before = x.installation.org.seen.length;
      const configuration = hostConfiguration({[boundary]: 'deny'});
      const host = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite});
      const attached = await (await host.as('owner-token')).attach(execution.ref);
      assert.deepEqual(attached.ref, execution.ref);
      const state = await attached.wait({signal: AbortSignal.timeout(20_000)}).catch(error => {
        t.diagnostic(JSON.stringify(diagnostics.slice(-4)));
        throw error;
      });
      assert.deepEqual((await attached.status()).terminal_error, state.terminal_error);
      assert.equal(state.status, 'failed', JSON.stringify(diagnostics.slice(-4)));
      assert.equal(state.run_id, (checkpoint.subject as RunCheckpointSubject).runId);
      assert.deepEqual(state.terminal_error, {
        code: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
        message: 'Resume revalidation failed; the continuation was not dispatched.',
      });
      assert.equal(state.result_available, false);
      assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
      assert.equal((await host.close())?.storeCleanupPending, false);
      assert.deepEqual(await retained(x), {holdings: [], objects: []});
      assert.deepEqual(ledger(), unsent);
      const reopened = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite});
      const saved = await (await (await reopened.as('owner-token')).attach(execution.ref)).status();
      assert.deepEqual([saved.run_id, saved.status, saved.terminal_error],
        [state.run_id, state.status, state.terminal_error]);
      await reopened.close();
      assert.equal(x.installation.org.seen.length, before);
      await assertNoLegacyModelDatabases(join(x.directory, 'state'));
    });
}

// The write reply to the first row is lost after it was sent. The outcome
// is unknown: the Run keeps reconciliation responsibility, and neither the
// resuming Host nor a later restart sends that row, or anything, again.
for (const targetRead of ['allow', 'delegate'] as const) {
  const title = targetRead === 'allow'
    ? 'an injected Effect Site resumes the same Run without resending a lost write'
    : 'a lost write reply keeps the approved Set unknown and is never resent after target-read approval';
  test(title, async t => {
    const configuration = hostConfiguration({read: targetRead});
    const installation = await installedEffect(t, {
      writes: [{resource: 'Test_Record__c', kind: 'update',
        fields: ['Name']}],
      org: {writableObjects: ['Other_Record__c'], loseWriteReplyOnce: true},
      principalId: owner, accountConfigurationWire: hostConfiguration()});
    const directory = await mkdtemp(join(scratch, 'host-'));
    t.after(() => process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'
    ? t.diagnostic(`Retained Salesforce Effect Host fixture: ${directory}`)
    : rm(directory, {recursive: true, force: true}));
    const root = join(directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const effect = await installation.load();
    const [mapping] = effect.mappings;
    effect.close();
    const x = {installation, directory, configuration,
      program: JSON.stringify(effectProgram({save: {update: {
        target: mapping.target, mapping: mapping.mappingRef,
        from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}},
      ids.map(id => ({id}))))};
    let held;
    if (targetRead === 'delegate') {
      const before = installation.org.seen.length;
      const first = await remoteHost(t, installation, directory, {configuration, combinedSite: true});
      const client = await first.as('owner-token');
      const submissionRef = client.newSubmission({nonce: 'salesforce-lost'});
      const execution = await client.startSource(x.program, {format: 'json', submissionRef});
      await waitFor(async () => (await execution.status()).status === 'waiting_checkpoint');
      const read = (await (await first.as('reviewer-token')).checkpoints()).items[0];
      assert.equal(read.kind, 'read_access');
      assert.equal(installation.org.seen.length, before);
      await first.close();
      await answer(t, x, read, 'approved', execution.ref.authorityScopeCid, true);
      const prepared = await remoteHost(t, installation, directory, {configuration, combinedSite: true});
      const attached = await (await prepared.as('owner-token')).attach(execution.ref);
      await waitFor(async () => (await attached.status()).status === 'waiting_checkpoint');
      const checkpoint = (await (await prepared.as('reviewer-token')).checkpoints()).items[0];
      assert.equal(checkpoint!.kind, 'effect_set');
      await prepared.close();
      held = {execution, checkpoint, submissionRef};
    } else held = await heldSet(t, x, 'salesforce-lost', true);
    const {execution, checkpoint, submissionRef} = held;
    const signed = await answer(t, x, checkpoint, 'approved',
      execution.ref.authorityScopeCid, true);
    assert.equal(writesOf(installation.org).length, 0);
    let priorCalls;
    for (let restart = 0; restart < 2; restart++) {
      const host = await remoteHost(t, installation, directory, {configuration, combinedSite: true});
      const client = await host.as('owner-token');
      const attached = await client.attach(execution.ref);
      assert.deepEqual(attached.ref, execution.ref);
      const state = await waitFor(async () => {
        const current = await attached.status();
        return ['failed', 'succeeded', 'needs_reconciliation']
          .includes(current.status) ? current : undefined;
      });
      assert.equal(state.status, 'needs_reconciliation');
      const found = await client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, execution.ref);
      const duplicates = await (await host.as('reviewer-token')).resolveCheckpoints(signed);
      assert.deepEqual(duplicates.results.map(item => item.status), ['duplicate']);
      const repeated = await client.startSource(x.program, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, execution.ref);
      assert.equal(writesOf(installation.org).length, 1);
      await host.close();
      const kept = await retained(x);
      assert.ok(kept.holdings.length > 0, 'unknown Effect keeps durable capture responsibility');
      assert.ok(kept.objects.length > 0);
      if (priorCalls !== undefined) assert.equal(installation.org.seen.length, priorCalls);
      priorCalls = installation.org.seen.length;
    }
    await assertNoLegacyModelDatabases(root);
  });
}

for (const entrance of ['source', 'program']) {
test(`target and commit approvals retain original data through public Host restarts: ${entrance}`, async t => {
  const x = await setup(t, {read: 'delegate'});
  const text = 'e\u0301\r\nline\rreturn\n' + JSON.stringify({nested: 'e\u0301'});
  const program = JSON.parse(x.program);
  const values = program.stages[0].steps[0].values;
  values.schema.original = {type: 'string', nullable: false};
  for (const row of values.rows) row.original = text;
  program.stages[0].results.rows.fields.push('original');
  x.program = JSON.stringify(program);
  const before = x.installation.org.seen.length;
  let host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration});
  const client = await host.as('owner-token');
  const submissionRef = client.newSubmission({nonce: 'exact-target-and-commit'});
  let run = entrance === 'program'
    ? await client.start(program, {submissionRef})
    : await client.startSource(x.program,
      {format: 'json', submissionRef});
  const ref = run.ref;
  await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
  const [read] = (await (await host.as('reviewer-token')).checkpoints()).items;
  assert.equal(read.kind, 'read_access');
  assert.equal(x.installation.org.seen.length, before);
  await host.close();
  await answer(t, x, read, 'approved', ref.authorityScopeCid);
  host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration});
  run = await (await host.as('owner-token')).attach(ref);
  await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
  const [commit] = (await (await host.as('reviewer-token')).checkpoints()).items;
  assert.equal(commit.kind, 'effect_set');
  assert.equal(writesOf(x.installation.org).length, 0);
  await host.close();
  await answer(t, x, commit, 'approved', ref.authorityScopeCid);
  host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration});
  run = await (await host.as('owner-token')).attach(ref);
  await waitFor(async () => (await run.status()).status === 'succeeded');
  const expected = ids.map(id => ({id, original: text}));
  assert.deepEqual(await run.result('answer').all(), expected);
  assert.equal(writesOf(x.installation.org).length, 2);
  await host.close();
  const calls = x.installation.org.seen.length;
  host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration});
  run = await (await host.as('owner-token')).attach(ref);
  assert.deepEqual(await run.result('answer').all(), expected);
  assert.equal(x.installation.org.seen.length, calls);
  await host.close();
});
}

function exactValueProgram(x: Setup) {
  const original = 'e\u0301\r\nline\rreturn\n' + JSON.stringify({nested: 'e\u0301'});
  const program = JSON.parse(x.program);
  const values = program.stages[0].steps[0].values;
  values.schema.original = {type: 'string', nullable: false};
  for (const row of values.rows) row.original = original;
  program.stages[0].results.rows.fields.push('original');
  x.program = JSON.stringify(program);
  return ids.map(id => ({id, original}));
}

for (const boundary of ['acquisition', 'effect_commit'] as const) {
  test(`integrated Run keeps a timed-out ${boundary} callback through shutdown retry on the combined journal`,
    {timeout: 20_000}, async t => {
    const x = await setup(t, {read: 'delegate'});
    const root = join(x.directory, 'state');
    t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    exactValueProgram(x);
    let host: Awaited<ReturnType<typeof remoteHost>>, run: Execution | undefined;
    const requestId = 'integrated-timeout-' + boundary;
    const installation = {configuration: x.configuration, combinedSite: true};
    if (boundary === 'effect_commit') {
      host = await remoteHost(t, x.installation, x.directory, installation);
      const client = await host.as('owner-token');
      run = await client.startSource(x.program,
        {format: 'json', submissionRef: client.newSubmission({nonce: requestId})});
      await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
      const [read] = (await (await host.as('reviewer-token')).checkpoints()).items;
      assert.equal(read.kind, 'read_access');
      await host.close();
      await answer(t, x, read, 'approved', run.ref.authorityScopeCid, true);
    }
    const calls: DecisionCall[] = [];
    const decide: Decide = (view, {signal}) => new Promise<unknown>(settle => {
      calls.push({view, signal, settle});
    });
    t.after(async () => {
      for (const call of calls) call.settle({decision: 'unavailable'});
      await new Promise(setImmediate);
    });
    const options = {...installation, decide,
      decisionOptions: {decisionTimeoutMs: 40, maxInFlightDecisions: 1, maxRetainedDecisions: 32,
        decide, answeringAuthorities: [signer.reviewerId]}};
    host = await remoteHost(t, x.installation, x.directory, options);
    if (run === undefined) {
      const client = await host.as('owner-token');
      run = await client.startSource(x.program,
        {format: 'json', submissionRef: client.newSubmission({nonce: requestId})});
    } else run = await (await host.as('owner-token')).attach(run.ref);
    await waitFor(() => calls.length === 1);
    assert.equal(calls[0]!.view.boundary, boundary);
    await waitFor(() => calls[0]!.signal.aborted);
    assert.equal(writesOf(x.installation.org).length, 0);
    assert.ok(!['succeeded', 'cancelled'].includes((await run.status()).status));
    let failure: CleanupFailure | undefined;
    await assert.rejects(host.close(), error => {
      failure = error as CleanupFailure;
      assert.equal((error as CleanupFailure).cleanupPending, true);
      assert.equal(typeof (error as CleanupFailure).cleanupHandle?.retry, 'function');
      return true;
    });
    const io = x.installation.org.seen.length;
    const handle = failure!.cleanupHandle;
    await assert.rejects(handle.retry(), error => (error as CleanupFailure).cleanupPending === true);
    assert.ok(handle.status().pending.length > 0,
      'deadline and repeated close cannot reclaim an unfinished callback');
    assert.equal(calls.length, 1);
    calls[0]!.settle({decision: 'permit', subject: calls[0]!.view.subject,
      authority: 'reviewer'});
    await new Promise(setImmediate);
    try { await handle.retry(); }
    catch (error) {
      const describe = (failure: ObservedFailure | undefined) => ({code: failure?.code, message: failure?.message,
        pending: failure?.cleanupHandle?.status?.(),
        errors: failure?.cleanupErrors?.map(item => ({owner: item.owner,
          code: item.error?.code, message: item.error?.message,
          status: item.error?.cleanupHandle?.status?.()}))});
      t.diagnostic(JSON.stringify({callbackBoundary: boundary, failure: describe(error as ObservedFailure)}));
      throw error;
    }
    assert.deepEqual(handle.status().pending, []);
    await handle.retry();
    await host.close();
    assert.equal(calls.length, 1, 'cleanup cannot ask for another decision');
    assert.equal(x.installation.org.seen.length, io,
      'late permit cannot dispatch or reacquire the timed-out Run');
    assert.equal(writesOf(x.installation.org).length, 0);
    const combinedCapture = boundary === 'effect_commit' ? observeEffectInput(root) : undefined;
    if (combinedCapture !== undefined) {
      assert.equal(combinedCapture.state, 'sealed');
      assert.equal(combinedCapture.completed, false);
      assert.equal(combinedCapture.generationPresent, true);
      assert.equal(combinedCapture.allocationPresent, true);
      assert.ok(combinedCapture.reservation);
      assert.equal(combinedCapture.reservation.objects, 1);
      assert.ok(combinedCapture.reservation.bytes > 0);
    }
    const restarted = await remoteHost(t, x.installation, x.directory, options);
    const attached = await (await restarted.as('owner-token')).attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    const cold = await attached.status();
    const coldStatus = cold.status;
    assert.equal(coldStatus, boundary === 'effect_commit' ? 'needs_reconciliation' : 'failed');
    if (boundary === 'effect_commit') {
      assert.equal(cold.next_action?.kind, 'reconcile_run');
      assert.equal((await attached.wait({signal: AbortSignal.timeout(2_000)})).status, coldStatus);
    }
    await restarted.close();
    assert.equal(calls.length, 1, 'restart does not request a replacement judgment');
    assert.equal(x.installation.org.seen.length, io, 'restart cannot resend the Run');
    if (combinedCapture !== undefined) assert.deepEqual(observeEffectInput(root), combinedCapture);
    await assertNoLegacyModelDatabases(root);
    t.diagnostic(JSON.stringify({boundary, configuredTimeoutMs: 40,
      runDefinitionCid: run.ref.runDefinitionCid, coldStatus, callbacks: calls.length,
      latePermitWrites: writesOf(x.installation.org).length}));
  });
}

for (const capacity of ['physical', 'retained']) {
test(`integrated Run shares one ${capacity} decision slot at target and commit across exact-value restarts`,
  {timeout: 30_000}, async t => {
  const x = await setup(t, {read: 'delegate'});
  const expected = exactValueProgram(x);
  const calls: DecisionCall[] = [];
  const decide: Decide = (view, {signal}) => new Promise<unknown>(settle => {
    calls.push({view, signal, settle});
  });
  t.after(async () => {
    for (const call of calls) call.settle({decision: 'unavailable'});
    await new Promise(setImmediate);
  });
  const options = {configuration: x.configuration, decide,
    decisionOptions: {decisionTimeoutMs: 5_000,
      maxInFlightDecisions: capacity === 'physical' ? 1 : 4,
      maxRetainedDecisions: capacity === 'retained' ? 1 : 32}};
  let host = await remoteHost(t, x.installation, x.directory, options);
  const client = await host.as('owner-token');
  let run = await client.startSource(x.program,
    {format: 'json', submissionRef: client.newSubmission({nonce: 'integrated-shared-slot'})});
  const ref = run.ref;
  let configurationCid, primaryRunId;
  for (const [index, boundary] of ['acquisition', 'effect_commit'].entries()) {
    await waitFor(() => calls.length === index + 1);
    const call = calls[index]!;
    assert.equal(call.view.boundary, boundary);
    configurationCid ??= call.view.subject.configuration_cid;
    assert.equal(call.view.subject.configuration_cid, configurationCid,
      'execution options never replace account-configuration identity');
    const before = diagnostics.length;
    const contenderClient = await host.as('owner-token');
    const contenderSubmissionRef = contenderClient.newSubmission({nonce: `integrated-contender-${index}`});
    if (capacity === 'retained') {
      await assert.rejects(contenderClient.startSource(x.program,
        {format: 'json', submissionRef: contenderSubmissionRef}),
      error => {
        assert.equal((error as ObservedFailure).code, 'SubmissionPreparationFailed');
        assert.deepEqual((getSubmissionOutcome(error) as Extract<SubmissionOutcome, {kind: 'preparation_failed'}>).problem,
          {code: 'ACTQL_E_DELEGATION_UNAVAILABLE', classification: 'operation_failed'});
        return true;
      });
    } else {
      const contender = await contenderClient.startSource(x.program,
        {format: 'json', submissionRef: contenderSubmissionRef});
      await waitFor(async () => (await contender.status()).status === 'failed');
      assert.ok(diagnostics.slice(before).some(value =>
        JSON.stringify(value).includes('ExecutionAuthorizationDecisionFailed')),
      JSON.stringify(diagnostics.slice(before)));
    }
    assert.equal(calls.length, index + 1, 'a second Run cannot acquire the owned slot');
    assert.equal(writesOf(x.installation.org).length, 0);
    call.settle({decision: 'defer', subject: call.view.subject});
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    const [checkpoint] = (await (await host.as('reviewer-token')).checkpoints()).items;
    assert.equal(checkpoint!.kind, index === 0 ? 'read_access' : 'effect_set');
    primaryRunId ??= (checkpoint!.subject as RunCheckpointSubject).runId;
    assert.equal((checkpoint!.subject as RunCheckpointSubject).runId, primaryRunId);
    await host.close();
    await answer(t, x, checkpoint, 'approved', ref.authorityScopeCid);
    host = await remoteHost(t, x.installation, x.directory, options);
    run = await (await host.as('owner-token')).attach(ref);
  }
  await waitFor(async () => (await run.status()).status === 'succeeded');
  assert.deepEqual(await run.result('answer').all(), expected);
  assert.equal(calls.length, 2, 'committed approvals do not request replacement judgments');
  assert.equal(writesOf(x.installation.org).length, 2);
  await host.close();
  t.diagnostic(JSON.stringify({runDefinitionCid: ref.runDefinitionCid,
    configurationCid, callbacks: calls.map(call => call.view.boundary),
    deniedContenders: 2, ...options.decisionOptions}));
});
}


function payloadCapacity(journal: string) {
  const db = new DatabaseSync(journal, {readOnly: true});
  try {
    const row = db.prepare(`SELECT coalesce(sum(reserved_bytes), 0) AS bytes,
      coalesce(sum(reserved_objects), 0) AS objects
      FROM actql_capacity WHERE namespace = 'publication_payload'`).get();
    assert.ok(row && typeof row.bytes === 'number' && typeof row.objects === 'number');
    return {bytes: row.bytes, objects: row.objects};
  } finally {
    db.close();
  }
}

// Run the same early faults with and without a refused input return. The
// installed Site and combined Journal own the capture and any cleanup retry.
for (const boundary of ['pre-send-abort', 'refresh-io', 'published'] as const) {
  for (const blockedCleanup of [false, true]) {
    test(`captured Run keeps ${boundary} payload custody${blockedCleanup ? ' through cleanup retry' : ''}`,
      {timeout: 20_000}, async t => {
      const x = await setup(t, {commit: 'allow'});
      const root = join(x.directory, 'state');
      const journal = join(root, 'state', 'client.sqlite3');
      t.after(observeLegacyModelDatabaseOpens(journal));
      const primary = new Error(`Injected captured ${boundary}`);
      const cleanupFailure = new Error('Injected input release failure');
      const resultLoans: JournalResultOwner[] = [];
      let captured = 0, aborts = 0, refreshes = 0, attempts = 0, released = 0;
      let blocked = blockedCleanup;
      const instrument: SiteFault = {hooks: hooks => ({...hooks, async prepareCaptured(facts) {
        const stage = await hooks.prepareCaptured(facts);
        assert.ok(stage && 'captureWire' in stage);
        const refreshPreflight = stage.apply.refreshPreflight;
        assert.ok(refreshPreflight);
        captured++;
        for (const {prepared} of stage.storedResults.results) {
          if (prepared !== undefined) resultLoans.push(prepared);
        }
        assert.ok(resultLoans.some(owner => owner.status().pending));

        if (boundary === 'pre-send-abort') {
          const signal = facts.signal;
          assert.ok(signal);
          const abort = new AbortController();
          abort.abort(primary);
          t.mock.method(signal, 'throwIfAborted', () => {
            aborts++;
            abort.signal.throwIfAborted();
          });
        }
        return {...stage,
          apply: {...stage.apply, async refreshPreflight(input) {
            refreshes++;
            if (boundary === 'refresh-io') throw primary;
            return refreshPreflight(input);
          }},
          async releaseInputs() {
            attempts++;
            if (blocked) throw cleanupFailure;
            await stage.releaseInputs();
            released++;
          }};
      }})};
      const options = {configuration: x.configuration, combinedSite: true};
      const host = await remoteHost(t, x.installation, x.directory, {...options, instrument});
      const client = await host.as('owner-token');
      const run = await client.startSource(x.program,
        {format: 'json', submissionRef: client.newSubmission({nonce: `captured-${boundary}-${blockedCleanup}`})});
      const published = boundary === 'published' ? await waitFor(async () => {
        const state = await run.status();
        return state.status === 'succeeded' && attempts > 0 ? state : undefined;
      }) : undefined;
      if (published === undefined) {
        await waitFor(() => boundary === 'pre-send-abort' ? aborts > 0 : refreshes > 0);
      }
      assert.equal(captured, 1);
      assert.equal(refreshes, boundary === 'pre-send-abort' ? 0 : 1);
      if (boundary === 'pre-send-abort') assert.ok(aborts > 0);
      const description = published === undefined ? undefined : await run.result('answer').describe();
      const beforeClose = await retained(x, {beforeCapture: true});
      const capacityBeforeClose = payloadCapacity(journal);
      const requests = x.installation.org.seen.length;
      assert.equal(writesOf(x.installation.org).length, published === undefined ? 0 : 2);

      if (blockedCleanup) {
        try {
          for (let retry = 0; retry < 2; retry++) {
            const before = attempts;
            await assert.rejects(host.close(), {code: 'ClientDispatchCleanupPending', pendingRefs: [run.ref]});
            assert.ok(attempts > before);
            assert.ok(resultLoans.some(owner => owner.status().pending));
            assert.equal(released, 0);
            assert.equal(x.installation.org.seen.length, requests);
          }
        } finally {
          blocked = false;
          await host.close();
        }
      } else {
        await host.close();
      }
      assert.equal(released, 1);
      assert.ok(resultLoans.every(owner => !owner.status().pending));
      await host.close();
      assert.equal(released, 1);
      const capacityAfterClose = payloadCapacity(journal);
      assert.ok(capacityAfterClose.bytes <= capacityBeforeClose.bytes);
      assert.ok(capacityAfterClose.objects <= capacityBeforeClose.objects);
      const afterClose = await retained(x, {beforeCapture: true});
      if (published !== undefined) {
        assert.ok(afterClose.holdings.length > 0 && afterClose.objects.length > 0);
        assert.deepEqual(afterClose, beforeClose);
      } else {
        assert.deepEqual(afterClose, {holdings: [], objects: []});
      }

      const restarted = await remoteHost(t, x.installation, x.directory, options);
      const attached = await (await restarted.as('owner-token')).attach(run.ref);
      const current = await attached.status();
      assert.deepEqual(attached.ref, run.ref);
      if (published !== undefined) {
        assert.equal(current.status, 'succeeded');
        assert.equal(current.run_id, published.run_id);
        assert.deepEqual(await attached.result('answer').describe(), description);
        assert.deepEqual(await attached.result('answer').all(), ids.map(id => ({id})));
      } else {
        assert.ok(!['succeeded', 'cancelled'].includes(current.status));
      }
      await restarted.close();
      assert.deepEqual(await retained(x, {beforeCapture: true}), afterClose);
      assert.deepEqual(payloadCapacity(journal), capacityAfterClose);
      assert.equal(x.installation.org.seen.length, requests);
      await assertNoLegacyModelDatabases(root);
    });
  }
}

test('a captured Checkpoint cannot switch an already retained payload owner to retirement',
  async t => {
  const x = await setup(t);
  const root = join(x.directory, 'state');
  t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  let captured: {stage: Extract<SiteCapture, {captureWire: string}>; control: HookFacts['control']} | undefined;
  const instrument: SiteFault = {hooks: hooks => ({...hooks, async prepareCaptured(facts: HookFacts) {
    const stage = await hooks.prepareCaptured(facts);
    assert.ok(stage && 'captureWire' in stage);
    captured = {stage, control: facts.control};
    return stage;
  }})};
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, instrument, combinedSite: true});
  const client = await host.as('owner-token');
  const run = await client.startSource(x.program,
    {format: 'json', submissionRef: client.newSubmission({nonce: 'captured-release-mode-conflict'})});
  const waiting = await waitFor(async () => {
    const current = await run.status();
    return current.status === 'waiting_checkpoint' && current.control?.physical_stop === 'confirmed'
      ? current : undefined;
  });
  assert.ok(captured);
  const {stage, control} = captured;
  assert.throws(() => releaseCompletedRunPreparedPayloads(
    stage.storedResults, control as Parameters<typeof releaseCompletedRunPreparedPayloads>[1]),
  {code: 'CompletedRunResultSetReleaseModeConflict'});
  await host.close();
  const kept = await retained(x);
  assert.ok(kept.holdings.length > 0 && kept.objects.length > 0);
  const cold = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const reopened = await (await cold.as('owner-token')).attach(run.ref);
  const current = await reopened.status();
  assert.deepEqual(reopened.ref, run.ref);
  assert.equal(current.run_id, waiting.run_id);
  assert.equal(current.status, 'waiting_checkpoint');
  await cold.close();
  assert.deepEqual(await retained(x), kept);
  assert.equal(writesOf(x.installation.org).length, 0);
  await assertNoLegacyModelDatabases(root);
});
