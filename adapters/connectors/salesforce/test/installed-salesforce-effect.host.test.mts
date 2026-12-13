// The installed Salesforce Effect behind the standard Remote HTTP Host and the
// public Client: submit, Preview, approval of the whole Set, Host restart,
// current checks, writes and the Named Result. The org is a local HTTPS mock.
import assert from 'node:assert/strict';
// The public update acceptance runs with the installed Effect's Host tests.
import './update-effect.acceptance.test.mjs';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mkdir, mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {connect, getSubmissionOutcome, type CheckpointSummary, type RunReference, type SubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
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
import type {createAuthorizationGate} from '../../../host-common/authorization-gate.mjs';
import {createHostObservationConnection} from '../../../host-common/observation.mjs';
import {recordCheckpointApproval} from '../../../host-common/checkpoint-approval.mjs';
import {releaseCompletedRunPreparedPayloads, isCompletedEffectfulPublicationCleanupFailure} from
  '../../../host-common/completed-run-publication.mjs';
import {completeInterruptedEffectRun} from '../../../host-node/effect-run-completion.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from
  '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {observeEffectInput} from '../../../../scripts/fixtures/observe-effect-input-retirement.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type FixtureOptions = NonNullable<Parameters<typeof installedEffect>[1]>;
type HostOptions = Parameters<typeof openInstalledRemoteHttpHost>[0];
type HostAuthorization = NonNullable<HostOptions['authorization']>;
type EffectSite = ReturnType<typeof createInstalledEffectSite>;
type EffectHooks = ReturnType<typeof salesforceEffectSiteHooks>;
type ExecuteFacts = Parameters<EffectSite['execute']>[0];
type ResumeFacts = Parameters<EffectSite['resume']>[0];
type ExecutionResult = Awaited<ReturnType<EffectSite['execute']>>;
type ExecutionCustody = Parameters<ExecuteFacts['retainExecution']>[0];
type SiteCapture = Awaited<ReturnType<EffectHooks['prepareCaptured']>>;
type CapturedStage = Extract<SiteCapture, {receipt: unknown}>;
type HookFacts = Parameters<EffectHooks['prepareCaptured']>[0];
function capturedReceiptStage(stage: SiteCapture): CapturedStage {
  assert.ok(stage !== undefined && 'receipt' in stage);
  return stage;
}
type RefreshInput = Parameters<CapturedStage['apply']['refreshPreflight']>[0];
type StoredResultOwner = CapturedStage['storedResults']['results'][number]['prepared'];
type PublicationExecution = NonNullable<CapturedStage['publication']['execution']>;
type OpenComputation = ExecuteFacts['openComputation'];
type StoreCapacity = {storedBytes: number | bigint; objectCount: number};
type Store = ExecuteFacts['store'] & {status(): StoreCapacity};
type FactSet = ExecuteFacts & ResumeFacts;
type Editable<T> = {-readonly [Key in keyof T]: T[Key]};
type EffectPath = 'execute' | 'resume';
type CleanupOwner = {close(): unknown; cleanup?(): unknown; cleanupPending?(): boolean};
type OwnerCalls = {name: string; close: number; cleanup: number; completed: boolean};
type CaptureTrace = {failure?: CleanupFailure; prepared: StoredResultOwner[]; stage?: CapturedStage;
  custody?: ExecutionCustody; result?: ExecutionResult; terminalRelease?: boolean; store?: Store};
type Diagnostic = {name: string; detail: unknown};
type GateResult = 'allow' | 'deny' | 'delegate';
type Configuration = {commit?: GateResult; read?: GateResult; denied?: string[]};
type SiteFault = {hooks?(hooks: EffectHooks): EffectHooks;
  facts?<T extends object>(facts: T, path: 'execute' | 'resume'): T;
  observeResult?(result: ExecutionResult): unknown; observeFailure?(error: unknown): unknown};
type Decide = NonNullable<NonNullable<Parameters<typeof createAuthorizationGate>[0]>['decide']>;
type DecisionCall = {view: Parameters<Decide>[0]; signal: AbortSignal; settle(value: unknown): void};
type RemoteOptions = Partial<Pick<HostOptions, 'beforeDispatch' | 'observation'>> &
  {decide?: Decide; resumeAfterAnswer?: boolean; configuration?: string; loseResolveReply?: boolean;
    decisionOptions?: Partial<HostAuthorization>; instrument?: SiteFault; combinedSite?: boolean};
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
  resumeAfterAnswer = true, beforeDispatch, decide, loseResolveReply = false,
  decisionOptions = {}, instrument, combinedSite = false, observation}: RemoteOptions = {}) {
  // The Host and its installed Site run under the same account text.
  const effect = await installation.load({
    accountConfigurationWire: configuration});
  const hooks = salesforceEffectSiteHooks(effect);
  // The real Host's original key installation owns persisted private
  // evidence across these restarts; an arbitrary fixture Buffer cannot
  // replace the Result constructor's independently selected original key.
  const site = createInstalledEffectSite({
    ...(instrument?.hooks?.(hooks) ?? hooks)} as unknown as Parameters<typeof createInstalledEffectSite>[0]);
  const effectInstallation = combinedSite ? site : {...site,
    async execute(facts: ExecuteFacts) {
      try {
        const result = await site.execute(instrument?.facts?.(facts, 'execute') ?? facts);
        instrument?.observeResult?.(result);
        return result;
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
    beforeDispatch, effectInstallation, observation,
    authorization: {accountConfiguration: configuration, reviewers,
      ...(combinedSite ? {} : {decide}),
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
async function heldSet(t: TestContext, x: Setup, requestId: string, combinedSite = false,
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
  decision: ReplyDecision, authorityScopeCid: string, combinedSite = false, observation?: HostOptions['observation']) {
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, resumeAfterAnswer: false, combinedSite, observation});
  const reviewer = await host.as('reviewer-token');
  const answered = await reviewer.resolveCheckpoints([{checkpoint,
    decision}], {signer: {...signer, authorityScopeCid}});
  assert.deepEqual(answered.results.map(item => item.status), ['committed']);
  await host.close();
  return answered.signed;
}

async function approvedSetResumes(t: TestContext, targets: string[], combinedSite = false, observeHost = false) {
    const x = await setup(t, {targets});
    const root = join(x.directory, 'state');
    const verifyOpens = combinedSite ? observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')) : undefined;
    if (verifyOpens !== undefined) t.after(verifyOpens);
    const events: string[] = [];
    const observation = () => observeHost
      ? (createHostObservationConnection({deliver(record) {events.push(record.event);}}) as HostOptions['observation']) : undefined;
    x.installation.org.setTargetName('observed-before');
    const {execution, checkpoint} = await heldSet(t, x, 'salesforce-set-a', combinedSite, observation());
    // Previewed, read and held: nothing written before approval.
    assert.equal(writesOf(x.installation.org).length, 0);
    await answer(t, x, checkpoint, 'approved',
      execution.ref.authorityScopeCid, combinedSite, observation());
    assert.equal(writesOf(x.installation.org).length, 0);
    const resumed = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite, observation: observation()});
    const attached = await (await resumed.as('owner-token'))
      .attach(execution.ref);
    await waitFor(async () => (await attached.status()).status ===
      'succeeded');
    assert.deepEqual(writesOf(x.installation.org).map(item =>
      item.path!.split('/').slice(-2).join('/')).sort(),
    targets.flatMap(resource => ids.map(id => `${resource}/${id}`)).sort());
    assert.deepEqual(await attached.result('answer').all(),
      ids.map(id => ({id})));
    await resumed.close();
    // Another restart: the same published Run, no further write.
    const again = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite, observation: observation()});
    const final = await (await again.as('owner-token')).attach(execution.ref);
    assert.equal((await final.status()).status, 'succeeded');
    assert.equal(writesOf(x.installation.org).length, 2 * targets.length);
    if (observeHost) await waitFor(() => events.includes('segment_ended'));
    await again.close();
    if (combinedSite) await assertNoLegacyModelDatabases(root);
}

test('an approved Salesforce Effect Set resumes after a restart and publishes once',
  t => approvedSetResumes(t, ['Test_Record__c'], true));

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

test('an immediate Salesforce Effect permit publishes once without a review', async t => {
  const x = await setup(t, {commit: 'allow'});
  const open = () => remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const host = await open();
  const owner = await host.as('owner-token');
  const run = await owner.startSource(x.program, {format: 'json',
    submissionRef: owner.newSubmission({nonce: 'salesforce-direct-permit'})});
  await waitFor(async () => {
    const {status} = await run.status();
    assert.notEqual(status, 'waiting_checkpoint');
    assert.notEqual(status, 'failed');
    return status === 'succeeded';
  });
  assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
  assert.equal(writesOf(x.installation.org).length, ids.length);
  await host.close();
  const again = await open();
  const saved = await (await again.as('owner-token')).attach(run.ref);
  assert.deepEqual(await saved.result('answer').all(), ids.map(id => ({id})));
  assert.equal(writesOf(x.installation.org).length, ids.length);
  await again.close();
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
  t => approvedSetResumes(t, resources, true));

test('an observed Salesforce Effect Set resumes its approval through the combined Journal',
  t => approvedSetResumes(t, resources, true, true));

test('an approved Salesforce Effect retries transient recovery on the same Host without duplicate writes',
  async t => {
    const x = await setup(t);
    const {execution, checkpoint} = await heldSet(t, x, 'effect-recovery-retry', true);
    await answer(t, x, checkpoint, 'approved', execution.ref.authorityScopeCid, true);
    assert.equal(writesOf(x.installation.org).length, 0);

    let preparations = 0;
    const instrumentation: RemoteOptions = {configuration: x.configuration, decisionOptions: {leaseMs: 1000}, combinedSite: true,
      instrument: {hooks: hooks => ({
        ...hooks,
        leaseMs: 1000,
        async prepareJournalRecovery(facts) {
          preparations++;
          assert.equal(writesOf(x.installation.org).length, 0);
          if (preparations === 1) throw new Error('TemporaryProviderPreparationFailure');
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
    assert.deepEqual(writesOf(x.installation.org).map(item =>
      [item.method, item.path!.split('/').slice(-2).join('/')]), ids.map(id => ['PATCH', 'Test_Record__c/' + id]));
    await host.close();

    const reopened = await remoteHost(t, x.installation, x.directory, instrumentation);
    const retained = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.equal((await retained.status()).status, 'succeeded');
    assert.equal((await retained.status()).run_id, completed.run_id);
    assert.equal(preparations, 2);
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

// One approval of the complete Set covers its two independent Resource
// tuples; each tuple still has to pass its current account decision.
test('an approved Set over two Resources resumes and writes each tuple once',
  t => approvedSetResumes(t, resources, true));

test('the same two-Resource Set in the other member order writes each once',
  t => approvedSetResumes(t, [...resources].reverse(), true));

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
  const {execution, checkpoint} = await heldSet(t, x, 'salesforce-set-b', true);
  await answer(t, x, checkpoint, 'rejected', execution.ref.authorityScopeCid, true);
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, combinedSite: true});
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  await waitFor(async () => ['failed', 'cancelled'].includes(
    (await attached.status()).status));
  assert.equal(writesOf(x.installation.org).length, 0);
  await host.close();
});

for (const {outcome, combinedSite} of [
  {outcome: 'rejected', combinedSite: false},
  {outcome: 'current-denial', combinedSite: false},
  {outcome: 'current-denial', combinedSite: true},
]) {
  test(`a target read ${outcome} leaves no provider I/O or retained capture${combinedSite ? ' on the combined Host' : ''}`, async t => {
    const x = await setup(t, {targets: resources, read: 'delegate'});
    const root = join(x.directory, 'state');
    if (combinedSite) t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    const before = x.installation.org.seen.length;
    let host = await remoteHost(t, x.installation, x.directory,
      {configuration: x.configuration, combinedSite});
    const client = await host.as('owner-token');
    const run = await client.startSource(x.program,
      {format: 'json', submissionRef: client.newSubmission({nonce: 'target-refusal-' + outcome})});
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    const checkpoint = (await (await host.as('reviewer-token')).checkpoints()).items[0];
    assert.equal(checkpoint!.kind, 'read_access');
    await host.close();
    await answer(t, x, checkpoint, outcome === 'rejected' ? 'rejected' : 'approved',
      run.ref.authorityScopeCid, combinedSite);
    const configuration = outcome === 'rejected' ? x.configuration : hostConfiguration({read: 'deny'});
    host = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite});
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
    assert.deepEqual(await retained(x, {beforeCapture: combinedSite}), {holdings: [], objects: []});
    if (combinedSite) {
      const cold = await remoteHost(t, x.installation, x.directory, {configuration, combinedSite});
      const restored = await (await cold.as('owner-token')).attach(run.ref);
      const saved = await restored.wait();
      assert.equal(saved.run_id, state.run_id);
      assert.equal(saved.status, expected);
      assert.deepEqual(saved.terminal_error, state.terminal_error);
      assert.equal(x.installation.org.seen.length, before);
      await cold.close();
      await assertNoLegacyModelDatabases(root);
    }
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

async function cancelAfterLostTargetAnswer(t: TestContext, combinedSite: boolean) {
  const x = await setup(t, {targets: resources, read: 'delegate'});
  const before = x.installation.org.seen.length;
  const root = join(x.directory, 'state');
  if (combinedSite) t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
  let host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, resumeAfterAnswer: false, loseResolveReply: true, combinedSite});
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
  host = await remoteHost(t, x.installation, x.directory, {configuration: x.configuration, combinedSite});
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
  if (combinedSite) {
    host = await remoteHost(t, x.installation, x.directory, {configuration: x.configuration, combinedSite});
    const reopened = await (await host.as('owner-token')).attach(execution.ref);
    assert.deepEqual(reopened.ref, execution.ref);
    assert.equal((await reopened.status()).status, 'cancelled');
    assert.deepEqual((await (await host.as('reviewer-token')).checkpoints()).items, []);
    assert.equal(x.installation.org.seen.length, before);
    await host.close();
    await assertNoLegacyModelDatabases(root);
  }
}

test('a lost target approval response retries the exact signed answer after restart without provider I/O',
  t => cancelAfterLostTargetAnswer(t, false));
test('a combined target approval can be replayed and the next read cancelled after restart',
  t => cancelAfterLostTargetAnswer(t, true));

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
      assert.equal((await host.close())?.storeCleanupPending, false);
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

// These are consuming combinations over one public Run, rather than sums of
// isolated gate tests. Every wrapped method delegates to the original owner.
function integratedFault(t: TestContext, selected: string) {
  const state: {armed: boolean; phase: string; injections: number; owners: OwnerCalls[];
    captures: number; recoveries: number; computes: number; custody?: ExecutionCustody} =
    {armed: true, phase: 'initial', injections: 0, owners: [], captures: 0, recoveries: 0, computes: 0};
  t.after(() => { state.armed = false; });
  const blocked = (name: string) => state.armed && name === selected;
  const fail = (name: string) => {
    state.injections++;
    throw Object.assign(new Error(`Integrated${name}Unavailable`),
      {code: `Integrated${name}Unavailable`});
  };
  const wrapOwner = <O extends CleanupOwner,>(owner: O, name: string): O => {
    const calls = {name, close: 0, cleanup: 0, completed: false};
    let closeEntered = false;
    state.owners.push(calls);
    return {...owner, async close() {
      calls.close++;
      if (blocked(name)) fail(name);
      closeEntered = true;
      const result = await owner.close();
      // A Compute close and its reclamation are distinct obligations.
      calls.completed = name !== 'computeClose' && result !== false &&
        owner.cleanupPending?.() !== true;
      return result;
    }, async cleanup() {
      calls.cleanup++;
      if (blocked(name)) fail(name);
      // Our injection can refuse before the original close is entered.
      // Strategy cleanup retries known releases; it does not initiate close.
      // Retain and enter that SAME original call before claiming its cleanup.
      if (!closeEntered) {
        closeEntered = true;
        await owner.close();
      }
      const result = await owner.cleanup!();
      calls.completed = result !== false && owner.cleanupPending?.() !== true;
      return result;
    }, cleanupPending: () => !closeEntered ||
      (owner.cleanupPending?.() ?? !calls.completed)} as O;
  };
  const stageOf = <T extends {releaseInputs?(): unknown; dispose?(): unknown},>(stage: T): T => ({...stage,
    ...(stage.releaseInputs === undefined ? {} : {releaseInputs() {
      if (blocked('inputs')) fail('inputs');
      return stage.releaseInputs!();
    }}), dispose() {
      if (blocked('stage')) fail('stage');
      return stage.dispose?.();
    }}) as T;
  const prepare = DatabaseSync.prototype.prepare;
  const exec = DatabaseSync.prototype.exec;
  const close = DatabaseSync.prototype.close;
  const ledgers = new Set();
  DatabaseSync.prototype.exec = function(sql) {
    if (sql.includes('CREATE TABLE IF NOT EXISTS effect_ledger_entries') &&
        state.phase === 'recovered') ledgers.add(this);
    return exec.call(this, sql);
  };
  DatabaseSync.prototype.close = function() {
    if (ledgers.has(this) && blocked('recoveredLedger')) fail('recoveredLedger');
    return close.call(this);
  };
  DatabaseSync.prototype.prepare = function(sql) {
    if (sql.includes('physical_close_confirmed = 1') && blocked('stopObservation')) {
      fail('stopObservation');
    }
    return prepare.call(this, sql);
  };
  t.after(() => {
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.exec = exec;
    DatabaseSync.prototype.close = close;
  });
  return Object.assign(state, {hooks: (hooks: EffectHooks) => ({...hooks,
    async prepareCaptured(facts: HookFacts) {
      state.phase = 'captured'; state.captures++;
      return stageOf(capturedReceiptStage(await hooks.prepareCaptured(facts)));
    },
    async prepareRecovered(facts: Parameters<EffectHooks['prepareRecovered']>[0]) {
      state.phase = 'recovered'; state.recoveries++;
      return stageOf((await hooks.prepareRecovered(facts))!);
    }}), facts<T extends object>(input: T, path: EffectPath): T {
      const facts = input as unknown as FactSet;
      const result = {...facts,
        retainExecution(owner: ExecutionCustody) {
          state.custody = owner;
          facts.retainExecution(owner);
        },
        effectAuthorization: async (options: Parameters<NonNullable<ExecuteFacts['effectAuthorization']>>[0]) => {
          const gate = await facts.effectAuthorization!(options);
          return wrapOwner(gate as unknown as CleanupOwner, 'commitClose');
        }} as unknown as Editable<FactSet>;
      if (path === 'execute') {
        if (facts.targetReads !== undefined) {
          result.targetReads = wrapOwner(facts.targetReads as unknown as CleanupOwner, 'targetClose') as unknown as FactSet['targetReads'];
        }
        result.openComputation = async (options: Parameters<OpenComputation>[0]) => {
          state.computes++;
          const opened = (await facts.openComputation(options))!;
          return {...opened,
            cleanupOwner: wrapOwner((opened!.cleanupOwner ?? opened!.execution)!, 'computeClose')};
        };
      } else if (facts.prepareTargetReads !== undefined) {
        result.prepareTargetReads = async (claimed: Parameters<NonNullable<ResumeFacts['prepareTargetReads']>>[0]) => {
          const gate = await facts.prepareTargetReads!(claimed);
          return gate === undefined ? undefined : wrapOwner(gate as unknown as CleanupOwner, 'targetClose') as unknown as FactSet['targetReads'];
        };
      }
      return result as unknown as T;
    }});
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

test('the injected Compute close owner retries its unentered original close before cleanup',
  async t => {
    const fault = integratedFault(t, 'computeClose');
    let closes = 0, cleanups = 0;
    const original = {close() {closes++;},
      cleanup() {cleanups++; return true;},
      // Strategy cleanup reports pending recoveries, not whether its close
      // has been entered. The wrapping fault still owns that original call.
      cleanupPending() {return false;}};
    const projected = fault.facts({openComputation: () =>
      ({execution: original})}, 'execute');
    const {cleanupOwner} = await (projected.openComputation as (ports: object) => unknown)({}) as
      {cleanupOwner: {close(): Promise<unknown>; cleanup(): Promise<boolean>}};
    await assert.rejects(cleanupOwner.close(), {code: 'IntegratedcomputeCloseUnavailable'});
    assert.equal(closes, 0);
    fault.armed = false;
    assert.equal(await cleanupOwner.cleanup(), true);
    assert.equal(closes, 1);
    assert.equal(cleanups, 1);
  });

for (const failed of ['targetClose', 'commitClose', 'inputs', 'computeClose',
  'stage', 'recoveredLedger', 'stopObservation']) {
  test(`integrated Run retains ${failed} custody across both approvals and exact-value restarts`,
    {timeout: 30_000}, async t => {
    const fault = integratedFault(t, failed);
    const x = await setup(t, {read: 'delegate'});
    const expected = exactValueProgram(x);
    const before = x.installation.org.seen.length;
    const options = {configuration: x.configuration, instrument: fault,
      decisionOptions: {decisionTimeoutMs: 250, maxInFlightDecisions: 1,
        maxRetainedDecisions: 32}};
    let host = await remoteHost(t, x.installation, x.directory, options);
    const client = await host.as('owner-token');
    let run = await client.startSource(x.program,
      {format: 'json', submissionRef: client.newSubmission({nonce: 'integrated-' + failed})});
    const ref = run.ref;
    let recoveredFailure: CleanupFailure | undefined;
    const closePhase = async (shouldFail: boolean) => {
      const io = x.installation.org.seen.length;
      if (shouldFail) {
        await assert.rejects(host.close(), error => {
          recoveredFailure = error as CleanupFailure;
          assert.equal((error as CleanupFailure).cleanupPending, true);
          assert.equal(typeof (error as CleanupFailure).cleanupHandle?.retry, 'function');
          assert.ok((error as CleanupFailure).cleanupHandle.status().pending.length > 0);
          return true;
        });
        assert.ok(fault.injections > 0, 'the selected physical failure must actually fire');
        const completed = fault.owners.filter(value => value.completed)
          .map(value => [value, value.close, value.cleanup] as const);
        fault.armed = false;
        await recoveredFailure!.cleanupHandle.retry();
        assert.deepEqual(recoveredFailure!.cleanupHandle.status().pending, []);
        await recoveredFailure!.cleanupHandle.retry();
        for (const [value, closes, cleanups] of completed) {
          assert.equal(value.close, closes, 'completed children are not closed twice');
          assert.equal(value.cleanup, cleanups, 'retry only visits pending children');
        }
      }
      const remaining = await host.close();
      if (remaining !== undefined) {
        assert.equal(remaining!.storeCleanupPending, false);
        assert.deepEqual(remaining!.pendingRetention, []);
      }
      assert.equal(x.installation.org.seen.length, io,
        'cleanup cannot reacquire or dispatch provider work');
    };
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    let [checkpoint] = (await (await host.as('reviewer-token')).checkpoints()).items;
    assert.equal(checkpoint!.kind, 'read_access');
    assert.equal(x.installation.org.seen.length, before);
    await closePhase(['targetClose', 'stopObservation'].includes(failed));
    await answer(t, x, checkpoint, 'approved', ref.authorityScopeCid);
    host = await remoteHost(t, x.installation, x.directory, options);
    run = await (await host.as('owner-token')).attach(ref);
    await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
    [checkpoint] = (await (await host.as('reviewer-token')).checkpoints()).items;
    assert.equal(checkpoint!.kind, 'effect_set');
    assert.deepEqual(run.ref, ref);
    assert.equal(writesOf(x.installation.org).length, 0);
    await closePhase(['commitClose', 'inputs', 'computeClose', 'stage'].includes(failed));
    await answer(t, x, checkpoint, 'approved', ref.authorityScopeCid);
    host = await remoteHost(t, x.installation, x.directory, options);
    run = await (await host.as('owner-token')).attach(ref);
    await waitFor(async () => (await run.status()).status === 'succeeded');
    assert.deepEqual(await run.result('answer').all(), expected);
    assert.equal(writesOf(x.installation.org).length, 2);
    await closePhase(failed === 'recoveredLedger');
    assert.equal(fault.computes, 1, 'approval and cleanup reuse the original computation');
    assert.equal(fault.captures, 1);
    assert.equal(fault.recoveries, 1);
    assert.ok(fault.injections > 0);
    const io = x.installation.org.seen.length;
    host = await remoteHost(t, x.installation, x.directory, options);
    run = await (await host.as('owner-token')).attach(ref);
    assert.equal((await run.status()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), expected);
    await host.close();
    assert.equal(x.installation.org.seen.length, io);
    t.diagnostic(JSON.stringify({baseline: '91ae3cb79fe7431e75fccfcb55a1ee59b84a5cc3',
      failure: failed, runDefinitionCid: ref.runDefinitionCid,
      injections: fault.injections, computes: fault.computes,
      captures: fault.captures, recoveries: fault.recoveries,
      writes: writesOf(x.installation.org).length}));
  });
}

for (const {boundary, combinedSite} of [
  {boundary: 'acquisition', combinedSite: false},
  {boundary: 'effect_commit', combinedSite: false},
  {boundary: 'acquisition', combinedSite: true},
  {boundary: 'effect_commit', combinedSite: true},
] as const) {
  const journal = combinedSite ? ' on the combined journal' : '';
  test(`integrated Run keeps a timed-out ${boundary} callback through shutdown retry${journal}`,
    {timeout: 20_000}, async t => {
    const x = await setup(t, {read: 'delegate'});
    const root = join(x.directory, 'state');
    if (combinedSite) t.after(observeLegacyModelDatabaseOpens(join(root, 'state', 'client.sqlite3')));
    exactValueProgram(x);
    let host: Awaited<ReturnType<typeof remoteHost>>, run: Execution | undefined;
    const requestId = 'integrated-timeout-' + boundary;
    if (boundary === 'effect_commit') {
      host = await remoteHost(t, x.installation, x.directory,
        {configuration: x.configuration, combinedSite});
      const client = await host.as('owner-token');
      run = await client.startSource(x.program,
        {format: 'json', submissionRef: client.newSubmission({nonce: requestId})});
      await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
      const [read] = (await (await host.as('reviewer-token')).checkpoints()).items;
      assert.equal(read.kind, 'read_access');
      await host.close();
      await answer(t, x, read, 'approved', run.ref.authorityScopeCid, combinedSite);
    }
    const calls: DecisionCall[] = [];
    const decide: Decide = (view, {signal}) => new Promise<unknown>(settle => {
      calls.push({view, signal, settle});
    });
    t.after(async () => {
      for (const call of calls) call.settle({decision: 'unavailable'});
      await new Promise(setImmediate);
    });
    const options = {configuration: x.configuration, decide, combinedSite,
      decisionOptions: {decisionTimeoutMs: 40, maxInFlightDecisions: 1, maxRetainedDecisions: 32,
        ...(combinedSite ? {decide, answeringAuthorities: [signer.reviewerId]} : {})}};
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
      t.diagnostic(JSON.stringify({callbackBoundary: boundary,
        retained: combinedSite ? undefined : await retained(x), failure: describe(error as ObservedFailure)}));
      throw error;
    }
    assert.deepEqual(handle.status().pending, []);
    await handle.retry();
    await host.close();
    assert.equal(calls.length, 1, 'cleanup cannot ask for another decision');
    assert.equal(x.installation.org.seen.length, io,
      'late permit cannot dispatch or reacquire the timed-out Run');
    assert.equal(writesOf(x.installation.org).length, 0);
    const combinedCapture = combinedSite && boundary === 'effect_commit' ? observeEffectInput(root) : undefined;
    if (combinedCapture !== undefined) {
      assert.equal(combinedCapture.state, 'sealed');
      assert.equal(combinedCapture.completed, false);
      assert.equal(combinedCapture.generationPresent, true);
      assert.equal(combinedCapture.allocationPresent, true);
      assert.ok(combinedCapture.reservation);
      assert.equal(combinedCapture.reservation.objects, 1);
      assert.ok(combinedCapture.reservation.bytes > 0);
    } else if (boundary === 'effect_commit') {
      const kept = await retained(x);
      assert.ok(kept.holdings.length > 0 && kept.objects.length > 0,
        'releasing process-local payloads cannot erase the durable capture');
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


// Fail only after the real Host has acquired a complete durable capture. The
// public Result's composite prepared handle can be instrumented without
// replacing the Store's physical holding owner or the ledger connection.
for (const boundary of ['pre-send-abort', 'refresh-io', 'published']) {
  for (const blockedCleanup of [false, true]) {
    test(`captured Run keeps ${boundary} payload custody${blockedCleanup ? ' through cleanup retry' : ''}`,
      {timeout: 20_000}, async t => {
      const x = await setup(t, {commit: 'allow'});
      const abort = new AbortController();
      const primary = new Error(`Injected captured ${boundary}`);
      const cleanupFailure = new Error('Injected prepared payload release');
      const state: CaptureTrace & {blocked: boolean; releases: number; inputs: number; disposals: number;
        captures: number; refusals: number; refreshes: number; publications: number} =
        {blocked: blockedCleanup, prepared: [], releases: 0, inputs: 0, disposals: 0, captures: 0,
          refusals: 0, refreshes: 0, publications: 0};
      t.after(() => { state.blocked = false; });
      const instrument: SiteFault = {
        observeFailure(error) { state.failure = error as CleanupFailure; },
        observeResult(result) { state.result = result; },
        hooks: hooks => ({...hooks, async prepareCaptured(facts: HookFacts) {
          const stage = capturedReceiptStage(await hooks.prepareCaptured(facts));
          state.captures++;
          state.stage = stage;
          assert.ok(state.prepared.length > 0);
          assert.ok(state.prepared.some(owner => owner!.status().pending));
          state.store = facts.store as Store;
          if (boundary === 'pre-send-abort') abort.abort(primary);
          return {...stage,
            apply: {...stage.apply, async refreshPreflight<Preflight extends RefreshInput['preflight']>(
              ...args: [Omit<RefreshInput, 'preflight'> & {preflight: Preflight}]) {
              state.refreshes++;
              if (boundary === 'refresh-io') throw primary;
              return stage.apply.refreshPreflight(...args);
            }},
            releaseInputs() { state.inputs++; return stage.releaseInputs!(); },
            dispose() { state.disposals++; return stage.dispose(); }};
        }}),
        facts: <T extends object,>(input: T) => {
          const facts = input as unknown as ExecuteFacts;
          return ({...facts, signal: abort.signal,
          ...(boundary !== 'published' ? {} : {store: {...facts.store,
            async commitEffectfulIndex(...args: Parameters<NonNullable<Store['commitEffectfulIndex']>>) {
              state.publications++;
              await facts.store.commitEffectfulIndex!(...args);
              // The second real Store call observes the committed index.
              const result = await facts.store.commitEffectfulIndex!(...args);
              assert.equal(result.idempotent, true);
              state.terminalRelease = true;
              return result;
            }}}),
          retainExecution(owner: ExecutionCustody) { state.custody = owner; facts.retainExecution(owner); },
          observePreEffectFailure() { state.refusals++; facts.observePreEffectFailure?.(); },
          async openComputation(options: Parameters<OpenComputation>[0]) {
            const opened = (await facts.openComputation(options))!;
            const original = opened.execution as unknown as PublicationExecution;
            return {...opened, cleanupOwner: opened.cleanupOwner ?? original,
              execution: {...original, async storePublicationResult(...args: Parameters<NonNullable<PublicationExecution['storePublicationResult']>>) {
                const stored = await original.storePublicationResult!(...args);
                const prepared = stored.prepared!;
                state.prepared.push(prepared);
                const release = async () => {
                  state.releases++;
                  if (state.blocked) throw cleanupFailure;
                  return prepared.release();
                };
                return {...stored, prepared: {status() {
                  // After Store transfer, a failed status observation still
                  // leaves the completed owner responsible for its release.
                  if (state.blocked && state.terminalRelease) throw cleanupFailure;
                  return prepared.status();
                }, release,
                  async retry() { await release(); return prepared.status(); }}};
              }}};
          }}) as unknown as T;
        },
      };
      const host = await remoteHost(t, x.installation, x.directory,
        {configuration: x.configuration, instrument,
          decisionOptions: {maxInFlightDecisions: 1, maxRetainedDecisions: 32}});
      const client = await host.as('owner-token');
      const run = await client.startSource(x.program,
        {format: 'json', submissionRef: client.newSubmission({nonce: `captured-${boundary}-${blockedCleanup}`})});
      if (boundary === 'published') {
        if (blockedCleanup) {
          await waitFor(() => state.failure !== undefined);
          assert.equal(state.failure!.cleanupPending, true);
          assert.equal(isCompletedEffectfulPublicationCleanupFailure(state.stage!.publication, state.failure), true);
          assert.equal(isCompletedEffectfulPublicationCleanupFailure(state.stage!.publication,
            Object.assign(new Error('Foreign provider cleanup'), {cleanupPending: true})), false);
          assert.equal(isCompletedEffectfulPublicationCleanupFailure({...state.stage!.publication,
            computation: {}} as unknown as Parameters<typeof isCompletedEffectfulPublicationCleanupFailure>[0], state.failure), false);
          assert.equal(typeof state.failure!.cleanupHandle?.retry, 'function');
          assert.ok((state.failure!.cleanupErrors! as readonly unknown[]).includes(cleanupFailure),
            'the common cleanup owner retains the original injected exception');
        }
        if (!blockedCleanup) await waitFor(() => state.result?.status === 'published');
        await waitFor(async () => (await run.status()).status === 'succeeded');
      } else {
        await waitFor(() => state.failure !== undefined);
        assert.equal(state.failure, primary, 'the original generic exception stays primary');
      }
      assert.equal(state.publications, boundary === 'published' ? 1 : 0,
        'pending cleanup never reenters completed publication');
      assert.equal(state.refusals, 0, 'generic failures are not definitive pre-send refusals');
      assert.equal(state.captures, 1);
      assert.equal(state.refreshes, boundary === 'pre-send-abort' ? 0 : 1);
      assert.equal(writesOf(x.installation.org).length, boundary === 'published' ? 2 : 0);
      const io = x.installation.org.seen.length;
      const capacity = state.store!.status();
      if (blockedCleanup) {
        let failure: CleanupFailure | undefined;
        await assert.rejects(host.close(), error => {
          failure = error as CleanupFailure;
          assert.equal((error as CleanupFailure).cleanupPending, true);
          assert.equal(typeof (error as CleanupFailure).cleanupHandle?.retry, 'function');
          return true;
        });
        assert.ok(state.releases > 0, 'captured payload cleanup was attempted');
        assert.equal(state.custody!.cleanupPending(), true);
        assert.equal(state.disposals, 0, 'ledger stays owned until payload cleanup finishes');
        await assert.rejects(failure!.cleanupHandle.retry());
        const releases = state.releases;
        state.blocked = false;
        try { await failure!.cleanupHandle.retry(); }
        catch (error) {
          t.diagnostic(JSON.stringify({code: (error as ObservedFailure).code,
            cleanup: (error as ObservedFailure).failures?.map(item => item.cleanup?.code)}));
          throw error;
        }
        assert.deepEqual(failure!.cleanupHandle.status().pending, []);
        if (boundary !== 'published') assert.ok(state.releases > releases);
        const completed = state.releases;
        await failure!.cleanupHandle.retry();
        assert.equal(state.releases, completed, 'completed payloads are not released twice');
      }
      let remaining;
      try { remaining = await host.close(); }
      catch (error) {
        t.diagnostic(JSON.stringify({boundary, blockedCleanup,
          code: (error as ObservedFailure).code, pending: (error as ObservedFailure).cleanupHandle?.status(),
          failures: (error as ObservedFailure).cleanupErrors?.map(item => ({owner: item.owner,
            code: item.error?.code, message: item.error?.message,
            stack: item.error?.stack, cleanupDiagnostic: item.error?.cleanupDiagnostic}))}));
        throw error;
      }
      if (remaining !== undefined) {
        assert.equal(remaining!.storeCleanupPending, false);
        assert.deepEqual(remaining!.pendingRetention, []);
      }
      assert.ok(state.prepared!.every(owner => owner!.status().pending === false),
        'no process-local prepared Result owner survives Host cleanup');
      assert.equal(state.custody!.cleanupPending(), false);
      assert.equal(state.publications, boundary === 'published' ? 1 : 0,
        'cleanup retries never repeat completed publication');
      assert.equal(state.inputs, 1, 'consumer pins are released once');
      assert.equal(state.disposals, 1, 'the ledger connection is disposed once');
      assert.equal(x.installation.org.seen.length, io, 'cleanup performs no provider I/O');
      const kept = await retained(x);
      if (boundary === 'published') {
        assert.ok(kept.holdings.length > 0 && kept.objects.length > 0,
          'terminal payload release cannot retire published Store custody');
      } else {
        assert.deepEqual(kept, {holdings: [], objects: []},
          'the existing Host owner retires an unheld capture after physical stop');
      }
      assert.ok(state.store!.status().storedBytes <= capacity.storedBytes,
        'cleanup never duplicates Store capacity');
      assert.ok(state.store!.status().objectCount <= capacity.objectCount);
      const restarted = await remoteHost(t, x.installation, x.directory,
        {configuration: x.configuration});
      const attached = await (await restarted.as('owner-token')).attach(run.ref);
      if (boundary === 'published') {
        assert.equal((await attached.status()).status, 'succeeded');
        assert.deepEqual(await attached.result('answer').all(), ids.map(id => ({id})));
      } else {
        assert.ok(!['succeeded', 'cancelled'].includes((await attached.status()).status));
      }
      await restarted.close();
      assert.equal(x.installation.org.seen.length, io, 'restart cannot duplicate the original Run');
      assert.equal(writesOf(x.installation.org).length, boundary === 'published' ? 2 : 0);
    });
  }
}


test('a captured Checkpoint cannot switch an already retained payload owner to retirement',
  async t => {
  const x = await setup(t);
  let captured: {stage: CapturedStage | undefined; control: HookFacts['control']} | undefined;
  const instrument: SiteFault = {hooks: hooks => ({...hooks, async prepareCaptured(facts: HookFacts) {
    captured = {stage: capturedReceiptStage(await hooks.prepareCaptured(facts)), control: facts.control};
    return captured.stage;
  }})};
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, instrument});
  const client = await host.as('owner-token');
  const run = await client.startSource(x.program,
    {format: 'json', submissionRef: client.newSubmission({nonce: 'captured-release-mode-conflict'})});
  await waitFor(async () => (await run!.status()).status === 'waiting_checkpoint');
  assert.throws(() => releaseCompletedRunPreparedPayloads(
    captured!.stage!.storedResults, captured!.control as Parameters<typeof releaseCompletedRunPreparedPayloads>[1]),
  {code: 'CompletedRunResultSetReleaseModeConflict'});
  await host.close();
  const kept = await retained(x);
  assert.ok(kept.holdings.length > 0 && kept.objects.length > 0);
  assert.equal(writesOf(x.installation.org).length, 0);
});


test('an interrupted captured Run keeps transferred custody after repeated receipt I/O failures',
  async t => {
  const x = await setup(t, {commit: 'allow', org: {loseWriteReplyOnce: true}});
  const primary = new Error('Injected receipt evidence I/O');
  const state: Omit<CaptureTrace, 'prepared'> & {blocked: boolean; reads: number; refusals: number; prepared?: StoredResultOwner[]} =
    {blocked: true, reads: 0, refusals: 0};
  t.after(() => { state.blocked = false; });
  const instrument: SiteFault = {
    observeFailure(error) { state.failure = error as CleanupFailure; },
    facts: <T extends object,>(input: T) => {
      const facts = input as unknown as ExecuteFacts;
      return ({...facts,
      retainExecution(owner: ExecutionCustody) { state.custody = owner; facts.retainExecution(owner); },
      observePreEffectFailure() { state.refusals++; facts.observePreEffectFailure?.(); },
      async openComputation(options: Parameters<OpenComputation>[0]) {
        const opened = (await facts.openComputation(options))!;
        const owner = (opened.cleanupOwner ?? opened.execution)!;
        return {...opened, cleanupOwner: {...owner,
          cleanup: () => state.blocked ? false : owner.cleanup()}};
      }}) as unknown as T;
    },
    hooks: hooks => ({...hooks, async prepareCaptured(facts: HookFacts) {
      const stage = capturedReceiptStage(await hooks.prepareCaptured(facts));
      state.prepared = stage.storedResults.results.map(result => result.prepared);
      state.stage = {...stage,
        releaseInputs() {
          if (state.blocked) throw new Error('Injected input pin release');
          return stage.releaseInputs!();
        },
        receipt: {...stage.receipt,
          async authorizeEvidenceRead() { state.reads++; throw primary; }}};
      return state.stage;
    }}),
  };
  const host = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration, instrument});
  const client = await host.as('owner-token');
  const run = await client.startSource(x.program,
    {format: 'json', submissionRef: client.newSubmission({nonce: 'captured-interrupted-receipt'})});
  await waitFor(() => state.failure !== undefined);
  assert.equal(state.failure!.primaryFailure!.code, 'ECONNRESET');
  assert.equal(state.failure!.cause, state.failure!.primaryFailure);
  assert.equal(state.failure!.completionFailure, primary);
  assert.equal(state.refusals, 0);
  assert.equal(state.reads, 1);
  assert.equal(state.custody!.cleanupPending(), true);
  const {apply, receipt, publication} = state.stage!;
  await assert.rejects(completeInterruptedEffectRun({apply, receipt, publication} as unknown as Parameters<typeof completeInterruptedEffectRun>[0], false),
    error => error === primary);
  assert.equal(state.reads, 2);
  assert.equal(writesOf(x.installation.org).length, 1);
  const io = x.installation.org.seen.length;
  state.blocked = false;
  await host.close();
  assert.ok(state.prepared!.every(owner => owner!.status().pending === false));
  assert.equal(state.custody!.cleanupPending(), false);
  const kept = await retained(x);
  assert.ok(kept.holdings.length > 0 && kept.objects.length > 0,
    'physical dispatch has transferred durable capture custody');
  const restarted = await remoteHost(t, x.installation, x.directory,
    {configuration: x.configuration});
  const attached = await (await restarted.as('owner-token')).attach(run.ref);
  assert.ok(!['succeeded', 'cancelled'].includes((await attached.status()).status));
  await restarted.close();
  assert.equal(x.installation.org.seen.length, io);
  assert.equal(writesOf(x.installation.org).length, 1,
    'neither interrupted completion nor cleanup can send the uncertain row again');
});
