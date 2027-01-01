import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {readFileSync, writeSync} from 'node:fs';
import {access, readdir, readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import type {AddressInfo} from 'node:net';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as pause} from 'node:timers/promises';
import tls from 'node:tls';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {getSubmissionAttempt} from '@actql/sdk';
import {connect, open, type CheckpointSummary, type InstalledModelSdkRegistration, type RunReference} from '@actql/node';
import {createRegisteredSdkProvider} from '@actql/provider-ai-sdk';
import {observeOwnScopedStateFds} from './conformance.mjs';
import {adoptedProviderBinding, adoptedRegisteredEvidence} from './adopted-registered-model-evidence.fixture.mjs';
import {failedProviderObservation, assertNoLegacyModelDatabases, modelJournalPath, observeLegacyModelDatabaseOpens, readCombinedModelJournal,
  readConfirmedModelResourceCut, fingerprintFixtureCombinedModelInput, omitFixtureCombinedModelInput, verifyFixtureCombinedModelInputStillAbsent} from './model-resource-cut.fixture.mjs';

type FixtureJsonPath = Parameters<typeof readFile>[0];
type SubmissionReference = ReturnType<Awaited<ReturnType<typeof open>>['newSubmission']>;
type RunCheckpoint = CheckpointSummary & {subject: Extract<CheckpointSummary['subject'], {kind: 'run_unit'}>};
type ConnectModelTls = (options: tls.ConnectionOptions, callback?: () => void) => tls.TLSSocket;

const [phase, caseId, adoptedProvisioner, sourceSha] = process.argv.slice(2);
const adopted = adoptedProvisioner !== undefined;
const park = phase === caseId, approve = phase === 'approve', expire = phase === 'expire';
assert(park || approve || expire || phase === 'cold');
assert.ok(adopted && sourceSha, 'Select the Native-adopted registered Checkpoint case');
assert.equal(process.env.OPENAI_API_KEY, undefined);
const rawDenied = caseId === 'registered-checkpoint-raw-denied';
const dualRefusal = caseId === 'registered-checkpoint-changed-route-revoked-https';
let revokedInfer: Buffer | undefined;
let readRevokedInfer = false;
const positiveHttps = caseId === 'registered-checkpoint-https';
const changedHttps = dualRefusal || caseId === 'registered-checkpoint-changed-route-https';
const httpsRoute = positiveHttps || changedHttps;
const changedRoute = changedHttps || caseId === 'registered-checkpoint-changed-route';
const providerUnavailable = caseId === 'registered-checkpoint-provider-unavailable';
const providerRefusal = changedRoute || providerUnavailable;
const missingBinding = caseId === 'registered-checkpoint-missing-binding';
assert(!expire || missingBinding);
const leaseExpired = caseId === 'registered-checkpoint-stale-lease';
const reportedRecovery = caseId === 'registered-checkpoint-reported-response-recovery';
const fault = leaseExpired ? 'expiry' : caseId === 'registered-checkpoint-link-ack-lost' ? 'claim'
  : caseId === 'registered-checkpoint-invalidation-ack-lost' ? 'entry' : undefined;
const positiveCheckpoint = caseId === 'registered-checkpoint' || positiveHttps;
assert(positiveCheckpoint || rawDenied || changedRoute || providerUnavailable || missingBinding || fault !== undefined || reportedRecovery);
assert(phase !== 'cold' || positiveCheckpoint || reportedRecovery || rawDenied || providerRefusal);
const refused = rawDenied || changedRoute || providerUnavailable || missingBinding || fault !== undefined;
const positiveSend = approve && !refused;
const put = (file: string, value: unknown) => writeFile(file, JSON.stringify(value), {mode: 0o600, flag: 'wx'});
const read = async <Value,>(file: FixtureJsonPath): Promise<Value> => JSON.parse(await readFile(file, 'utf8')) as Value;
const sha256 = (bytes: Buffer): `sha256:${string}` => ('sha256:' + createHash('sha256').update(bytes).digest('hex')) as `sha256:${string}`;
const cidFormat = /^sha256:[0-9a-f]{64}$/u;

function observeModelOriginals(ref: RunReference, adoptedCheckpointCid?: string) {
  const database = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const run = database.prepare(`SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(ref.runDefinitionCid);
    assert.equal(typeof run?.record_key, 'string');
    assert(run?.body instanceof Uint8Array);
    const original = JSON.parse(Buffer.from(run.body).toString('utf8'));
    const {delete_by: deleteBy} = JSON.parse(JSON.parse(original.local_run_policy_originals).retention_policy_wire);
    assert(Number.isFinite(Date.parse(deleteBy)));
    const originalKeys = adoptedCheckpointCid === undefined
      ? database.prepare(`SELECT record_key FROM actql_records WHERE namespace = 'client_model_resource_cut'
        AND record_key > ? AND record_key < ? AND length(record_key) = 215 ORDER BY record_key`)
        .all(run.record_key + ':', run.record_key + ';')
      : database.prepare(`SELECT record_key FROM actql_records WHERE namespace = 'effect_review_custody'
        AND record_key = ?`).all(adoptedCheckpointCid);
    const keys = originalKeys.map(({record_key}) => {
      assert(typeof record_key === 'string');
      return record_key;
    });
    const reservation = adoptedCheckpointCid === undefined ? undefined :
      database.prepare(`SELECT reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' AND reservation_key = ?`).get('effect-review:' + adoptedCheckpointCid);
    return {deleteBy, run: sha256(Buffer.from(run.body)), keys, reservation};
  } finally {database.close();}
}
const providerId = 'models/http', task = 'model-task:first', selector = 'fixture-selector';
const program = {version: 'actql/0.1', id: 'normal-text',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: false}},
      rows: [{id: 'original-text', text: 'first'}]}, as: 'input'},
    {assert_rows: {unique_by: ['id']}, as: 'unique'},
    {infer: {contract: task, key: 'id', input: {text: {field: 'text'}}}, as: 'inferred'}],
    results: {answer: {from: 'inferred', fields: ['id', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'answer'}}}};
const checkModelAvailability = park && positiveCheckpoint;
const endpoint = 'https://api.openai.com/v1/chat/completions';
const taskCid = 'sha256:35c61f54ca9853031befb1adb0e5230c14d616d6ba776bdab78a1bd9432177a1';
const handling = {schema: 'actql.contract/0.1', id: 'openai-public-provider-contract',
  version: '1', kind: 'request_data_handling', body: {accepted_classifications: ['public'], allowed_regions: ['global'],
    retention: 'provider_contract', training_use: 'forbidden'},
  cid: 'sha256:2c582952a0c9a6de0dc7fd58b1411207a0eac0c02fe75c2c61a39bf2e6942c54'};
const provider = new URL(import.meta.resolve('@actql/provider-ai-sdk'));
const adapterVersion = (await read<{version: string}>(new URL('package.json', provider))).version;
const sdkModule = createRequire(provider).resolve('@ai-sdk/openai');
const sdkVersion = (await read<{version: string}>(resolve(sdkModule, '../../package.json'))).version;
assert.equal(sdkVersion, '4.0.91');
const image = async (path: string, file: FixtureJsonPath, packageName: string, version: string) => Object.freeze({path, packageName, version,
  cid: sha256(await readFile(file))});
const adapter = await image('_internal/openai-chat.mjs', new URL('_internal/openai-chat.mjs', provider),
  '@actql/provider-ai-sdk', adapterVersion);
const lock = await image('npm-shrinkwrap.json', new URL('npm-shrinkwrap.json', provider),
  adapter.packageName, adapter.version);
const sdk = await image('dist/index.js', sdkModule, '@ai-sdk/openai', sdkVersion);
// On reopen this case no longer offers the selected route. A valid different
// registration keeps Host startup independent from the refusal of this Run.
const activeSelector = !park && providerUnavailable ? 'replacement-selector' : selector;
const resolvedModel = !park && providerRefusal ? 'replacement-chat' : 'fixture-chat';
const routes = Object.freeze([Object.freeze({selector: activeSelector, modelId: resolvedModel, apiMode: 'chat_completions', endpoint,
  structuredCapability: Object.freeze({operation: 'structured_generate', adapter: 'supported', model: 'supported'}),
  providerOptions: Object.freeze({store: false, strictJsonSchema: true}),
  credential: Object.freeze({reference: 'OPENAI_API_KEY', header: 'authorization'})})]);
const modelSdkRegistrations: readonly InstalledModelSdkRegistration[] = Object.freeze([Object.freeze({providerId, defaultSelector: activeSelector, routes,
  adapter, lock, sdk: Object.freeze({...sdk, exportName: 'createOpenAI'})})]);
if (park) {
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'project.key', '-out', 'project.crt',
    '-days', '1', '-subj', '/CN=api.openai.com', '-addext', httpsRoute
      ? 'subjectAltName=DNS:api.openai.com,IP:127.0.0.1' : 'subjectAltName=DNS:api.openai.com'], {stdio: 'ignore'});
  if (adopted) {
    await put('adopted-model-project.json', {resultNames: ['answer'], handling, configuredHttps: httpsRoute, tasks: [{
      task, provider: providerId, selector, providerKind: 'openai', credential: 'OPENAI_API_KEY', denyRawCapture: rawDenied,
      endpoint, apiMode: 'chat_completions', adapterCid: adapter.cid,
      sdk: {packageName: sdk.packageName, version: sdk.version, lockCid: lock.cid},
      instructions: 'Return the exact boolean.', input: {text: 'string'}, output: {answer: 'boolean'},
    }]});
    const checkArguments: string[] = [];
    if (checkModelAvailability) {
      await put('registered-model-check.json', program);
      checkArguments.push(resolve('registered-model-check.json'));
    }
    execFileSync(process.execPath, [adoptedProvisioner!, resolve('.state'), resolve('project.crt'), sourceSha!,
      resolve('adopted-model-project.json'), ...checkArguments], {timeout: 30000, stdio: 'pipe'});
  }
}
const secret = 'registered-checkpoint-synthetic-key';
let tlsAttempts = 0, posts = 0, credentialReads = 0, peerConnections = 0;
let resourceCutBeforeSend = false;
let peer: Server | undefined;
let remote: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
let listener: Server | undefined, hostPort: number | undefined;
let intentConflict: string | undefined;
async function closeRemote() {
  if (listener?.listening) {
    const server = listener;
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
  await remote?.close();
  remote = undefined;
}
const originalEnv = process.env, originalConnect = tls.connect;
let advancedTime: number | undefined, terminalCause: string | undefined, firstClose = 'unobserved';
let approval: typeof checkpointIdentity, scopedStateFd0, typedResult;
let registeredEvidence: ReturnType<typeof adoptedRegisteredEvidence> | undefined;
function identityOf(checkpoint: RunCheckpoint) {
  return {checkpointId: checkpoint.checkpointId, checkpointCid: checkpoint.checkpointCid,
    runId: checkpoint.subject.runId, runDefinitionCid: checkpoint.subject.runDefinitionCid};
}
type CheckpointIdentity = ReturnType<typeof identityOf>;
let checkpointIdentity: CheckpointIdentity | undefined;
let expiryControl: {reference: RunReference; checkpointIdentity: CheckpointIdentity} | undefined;
let invalidSignatureTarget: CheckpointIdentity | undefined;
let reviewRetired: boolean | undefined;
let originalInputFingerprint: string | undefined;
let invalidSignatureReason: string | undefined;
let unavailableProviderTerminal: 'failed' | undefined;
let missingOriginalExit: {trigger: 'cancel' | 'expire'; status: 'cancelled'; checkpointListed: false} | undefined;
const usageCounts = {authorize: 0, capture: 0, record: 0};
const RealDate = Date, realNow = RealDate.now;
function installFixtureClock() {
  globalThis.Date = new Proxy(RealDate, {
    construct(target, args, receiver) {
      return Reflect.construct(target, args.length === 0 && advancedTime !== undefined ? [advancedTime] : args, receiver);
    },
    get(target, property, receiver) {
      if (property !== 'now') return Reflect.get(target, property, receiver);
      return () => {
        if (leaseExpired && advancedTime !== undefined) reached();
        return advancedTime ?? realNow();
      };
    },
  });
}
function assertNoModelEntries(journal: DatabaseSync) {
  for (const namespace of ['client_model_call_ordinals', 'client_model_call_originals', 'client_model_call_settlements']) {
    assert.equal(journal.prepare('SELECT 1 FROM actql_records WHERE namespace = ? LIMIT 1').get(namespace), undefined);
  }
}

function assertNoModelRun() {
  const database = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    assert.equal(database.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get(), undefined);
    assertNoModelEntries(database);
  } finally {database.close();}
}

function claimRecord(database: DatabaseSync, definitionCid: string) {
  const row = database.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(definitionCid);
  if (!(row?.body instanceof Uint8Array)) return;
  const run = JSON.parse(Buffer.from(row.body).toString('utf8'));
  const checkpoint = run.checkpoint && JSON.parse(run.checkpoint);
  if (!checkpoint?.resume_intent) return;
  const lease = JSON.parse(checkpoint.resume_intent);
  return {runId: JSON.parse(run.run_definition).run_id, revision: Number(row.revision),
    state: lease.state as string, generation: Number(lease.generation), lease_expires_ms: Number(lease.lease_expires_ms),
    digest: createHash('sha256').update(row.body).digest('hex')};
}
function readClaim(database: DatabaseSync, definitionCid: string) {
  const record = claimRecord(database, definitionCid);
  assert(record && record.state === 'claimed');
  return record;
}
let reached: () => void;
const observed = new Promise<void>(resolve => {reached = resolve;});
let pendingRevision: number | undefined;
let claimed: ReturnType<typeof readClaim> | undefined;
let lostAck: 'claim' | 'entry' | undefined;
let entryDigest: string | undefined;
function entryOriginal(database: DatabaseSync) {
  const rows = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_model_call_originals' LIMIT 2").all();
  if (!rows.length) return;
  assert.equal(rows.length, 1);
  const body = rows[0].body;
  assert(body instanceof Uint8Array);
  assert.equal(JSON.parse(Buffer.from(body).toString('utf8')).run_definition_cid, leaseDefinitionCid);
  return createHash('sha256').update(body).digest('hex');
}
const databasePrototype = DatabaseSync.prototype;
const realExec = databasePrototype.exec;
const stopObservingOpens = observeLegacyModelDatabaseOpens();
let stoppedRunId: string | undefined;
let leaseDefinitionCid: string | undefined;
let approvalReference: RunReference | undefined;
function reportedSettlement(ref: RunReference) {
  const {journal, entrySha256, settlementSha256, providerBindingCid} = readCombinedModelJournal(ref, 'SavedFailure',
    false, (scope, slot) => adoptedProviderBinding(resolve('.state'), ref.runDefinitionCid, scope, slot));
  const registeredEvidence = adoptedRegisteredEvidence(resolve('.state'), ref.runDefinitionCid, true);
  assert.equal(registeredEvidence.length, 1);
  const [saved] = registeredEvidence;
  assert.equal(saved.state, 'SavedFailure');
  assert.deepEqual([saved.attemptCid, saved.slotCid, saved.modelTaskCid, saved.providerId],
    [journal.attemptCid, journal.slotCid, taskCid, providerId]);
  assert.match(settlementSha256!, cidFormat);
  return {journal, registeredEvidence, settlement: {entrySha256, settlementSha256, providerBindingCid}};
}
function stopAfterReportedSettlement(database: DatabaseSync, ref: RunReference) {
  const original = database.prepare(`SELECT record_key FROM actql_records
    WHERE namespace = 'client_model_call_settlements' LIMIT 2`).all();
  if (original.length === 0) return;
  const {journal, registeredEvidence, settlement} = reportedSettlement(ref);
  assert.deepEqual(original.map(row => row.record_key), [journal.attemptCid]);
  assert.equal(journal.runId, stoppedRunId);
  assert.deepEqual(approval, checkpointIdentity);
  assert.deepEqual([tlsAttempts, peerConnections, posts], [1, 1, 1]);
  assert.equal(resourceCutBeforeSend, true);
  stopObservingOpens();
  writeSync(1, JSON.stringify({caseId, phase, reference: ref, pid: process.pid, adapter, lock, sdk, taskCid,
    legacyDatabaseOpens: 0, stoppedAfterSettlement: true, journal, registeredEvidence, settlement, checkpointIdentity, tlsAttempts, peerConnections, posts}) + '\n');
  // Exit from the COMMIT hook before the Run can publish or return its lease.
  process.exit(0);
}
if (approve && (fault || reportedRecovery)) {
  // The Store captures exec when it opens. Arm only after locating the Run.
  databasePrototype.exec = function (sql) {
    realExec.call(this, sql);
    if (sql !== 'COMMIT' || leaseDefinitionCid === undefined || advancedTime !== undefined || lostAck !== undefined ||
        this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() === undefined) return;
    if (reportedRecovery) return stopAfterReportedSettlement(this, approvalReference!);
    // First observe the signed pending revision, then the committed claim with
    // no Entry. Only the Entry case allows the next transaction to start.
    const saved = claimRecord(this, leaseDefinitionCid);
    if (!saved) return;
    assert.equal(saved.runId, stoppedRunId);
    if (saved.state === 'pending') {
      pendingRevision = saved.revision;
      return;
    }
    if (saved.state !== 'claimed') return;
    if (!claimed) {
      assert(pendingRevision !== undefined && pendingRevision < saved.revision);
      assert(saved.lease_expires_ms > realNow());
      assertNoModelEntries(this);
      claimed = saved;
      if (leaseExpired) {
        advancedTime = claimed.lease_expires_ms;
        return;
      }
      if (fault === 'entry') return;
    } else {
      assert.deepEqual(saved, claimed);
      entryDigest = entryOriginal(this);
      if (!entryDigest) return;
    }
    assert(fault === 'entry' || fault === 'claim');
    lostAck = fault;
    reached();
    throw Object.assign(new Error('FixtureCommitResponseLost'), {code: 'FixtureCommitResponseLost'});
  };
}
try {
  process.env = new Proxy(originalEnv, {get(target, key, receiver) {
    if (key === 'OPENAI_API_KEY') credentialReads++;
    return Reflect.get(target, key, receiver);
  }});
  if (positiveSend) {
    const cert = await readFile('project.crt');
    tls.setDefaultCACertificates([...tls.getCACertificates('default'), cert.toString('utf8')]);
    peer = createServer({cert, key: await readFile('project.key')}, async (request, response) => {
      posts++;
      if (adopted) {
        const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
        try {
          const entries = journal.prepare(`SELECT body FROM actql_records
            WHERE namespace = 'client_model_call_originals'
              AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ? LIMIT 2`)
            .all(approvalReference!.runDefinitionCid);
          assert.equal(entries.length, 1);
          const [entered] = entries;
          assert(entered.body instanceof Uint8Array);
          const entry = JSON.parse(Buffer.from(entered.body).toString('utf8'));
          const run = journal.prepare(`SELECT body FROM actql_records
            WHERE namespace = 'client_runs' AND record_key = ?`).get(entry.request_scope_cid);
          assert(run?.body instanceof Uint8Array);
          const original = JSON.parse(Buffer.from(run.body).toString('utf8'));
          assert.deepEqual([original.dispatch_reserved, original.physical_start_claimed,
            JSON.parse(original.run_definition).run_id], [true, true, stoppedRunId]);
        } finally {journal.close();}
      } else assert.equal(readConfirmedModelResourceCut().runId, stoppedRunId);
      resourceCutBeforeSend = true;
      assert.equal(request.headers.host, 'api.openai.com');
      assert.equal((request.socket as tls.TLSSocket & {servername?: string}).servername, 'api.openai.com');
      assert.equal(request.headers.authorization, 'Bearer ' + secret);
      assert.equal(request.url, '/v1/chat/completions');
      let body = '';
      for await (const chunk of request) { body += chunk; assert(body.length <= 32768); }
      const parsed = JSON.parse(body);
      assert.equal(parsed.model, 'fixture-chat');
      assert.equal(parsed.store, false);
      assert.deepEqual(JSON.parse(parsed.messages[1].content), {text: 'first'});
      response.setHeader('content-type', 'application/json');
      const bodyWire = JSON.stringify({id: 'original-registered-checkpoint', object: 'chat.completion', created: 1,
        model: 'fixture-chat', choices: [{index: 0, message: {role: 'assistant', content: '{"answer":true}'},
          finish_reason: reportedRecovery ? 'length' : 'stop'}],
        usage: {prompt_tokens: 2, completion_tokens: 3, total_tokens: 5}});
      response.end(bodyWire);
    });
    peer.on('connection', () => {peerConnections++;});
    peer.listen(0, '127.0.0.1');
    await new Promise(resolve => peer!.once('listening', resolve));
  }
  tls.connect = ((options: tls.ConnectionOptions, ...args: [callback?: () => void]) => {
    // The SDK's loopback Host connection is independent of provider transport.
    if (hostPort !== undefined && options.host === '127.0.0.1' && Number(options.port) === hostPort) {
      return (originalConnect as ConnectModelTls).call(tls, options, ...args);
    }
    assert.equal(++tlsAttempts, 1);
    assert(positiveSend);
    assert.equal(options.host, 'api.openai.com');
    assert.equal(options.servername, 'api.openai.com');
    assert.equal(Number(options.port), 443);
    assert.notEqual(options.rejectUnauthorized, false);
    return (originalConnect as ConnectModelTls).call(tls,
      {...options, host: '127.0.0.1', port: (peer!.address() as AddressInfo).port}, ...args);
  }) as typeof tls.connect;
  let waitingFor: typeof fault;
  const signer = {keyId: 'registered-model-reviewer-key', reviewerId: 'registered-model-reviewer'};
  const key = await readFile('.state/source/' + signer.keyId + '.pem', 'utf8');
  const dataHandlingContractWire = JSON.stringify(handling);
  const modelTransport = () => createRegisteredSdkProvider({providerId, dataHandlingContractWire,
    generation: {temperature: 0, topP: 1, maxOutputTokens: 100},
    transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 1000},
    budget: {maxCalls: 2n, maxRows: 2, maxTokens: 1000n, maxCostUnits: 100000n, maxDurationMs: 1000n}});
  const runFile = expire ? 'expiry-run.json' : 'run-0.json';
  const checkpointFile = expire ? 'expiry-checkpoint.json' : 'checkpoint.json';
  const submissionFile = expire ? 'expiry-submission.json' : 'submission-0.json';
  let reference = park ? undefined : await read<RunReference>(runFile);
  if (reportedRecovery && phase === 'cold') {
    const saved = new DatabaseSync(modelJournalPath, {readOnly: true});
    try { advancedTime = readClaim(saved, reference!.runDefinitionCid).lease_expires_ms + 1; }
    finally { saved.close(); }
    installFixtureClock();
  }
  const missingBindingEvidence = !park && missingBinding ? omitFixtureCombinedModelInput(reference!) : undefined;
  const intactOnReopen = !park && providerRefusal ? fingerprintFixtureCombinedModelInput(reference!) : undefined;
  if (expire) {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    advancedTime = Date.parse(checkpoint.expiresAt) + 1;
    installFixtureClock();
  }
  let physicalStarts = 0;
  const observe = (name: string) => {
    if (name === 'physical_start_reserved') physicalStarts++;
  };
  let unregisteredCheck;
  if (checkModelAvailability) {
    const withoutRegistration = await open({stateDir: '.state', installation: {authorization: {observe}}});
    try {
      const check = await withoutRegistration.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      assert.deepEqual(check.report.runnable, {verdict: 'no', reasons: [{code: 'implementation_limit'}]});
      unregisteredCheck = {verdict: check.report.verdict, runnable: check.report.runnable};
      const submissionRef = withoutRegistration.newSubmission({nonce: 'registered-model-without-sdk-runtime'});
      await assert.rejects(withoutRegistration.run(program, {submissionRef}));
    } finally {await withoutRegistration.close();}
    assert.deepEqual([physicalStarts, tlsAttempts, posts, credentialReads], [0, 0, 0, 0]);
    assertNoModelRun();
  }
  const openClient = async () => {
    const installation = {modelSdkRegistrations, llm: {transport: modelTransport()},
      ...(checkModelAvailability ? {authorization: {observe}} : {})};
    if (!httpsRoute) return open({stateDir: '.state', installation});
    const principal = 'numeric-operator', cert = await readFile('project.crt');
    tls.setDefaultCACertificates([...tls.getCACertificates('default'), cert.toString('utf8')]);
    remote = await openInstalledRemoteHttpHost({directory: resolve('.state'), ...installation,
      authenticate: header => header === 'Bearer fixture-owner' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization: 'source-free-values',
        ...(checkModelAvailability ? {observe} : {}),
        currentAccount: id => {
          if (id !== principal) return;
          if (revokedInfer === undefined) return readFileSync('.state/source/account.json');
          readRevokedInfer = true;
          return revokedInfer;
        }}});
    const server = listener = createServer({cert, key: await readFile('project.key')}, remote.handler);
    await new Promise<void>((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
    hostPort = (server.address() as AddressInfo).port;
    return connect({mode: 'remote', durability: 'durable', token: 'fixture-owner', endpoint: 'https://127.0.0.1:' + hostPort + '/'});
  };
  let refusalJournal;
  // Local captures Date.now when opening. Advance only at the original claim.
  if (approve && leaseExpired) installFixtureClock();
  const client = await openClient();
  try {
    assert.equal(credentialReads, 0);
    if (checkModelAvailability) {
      const check = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      assert.deepEqual(check.report.runnable, {verdict: 'yes', reasons: []});
      const explanation = await client.explain(program);
      assert.equal(explanation.plan.provider_io, 0);
      assert.deepEqual(explanation.context.items.filter(item => item.kind === 'model_task').map(item => item.task_id),
        [task]);
      assert.deepEqual([physicalStarts, tlsAttempts, posts, credentialReads], [0, 0, 0, 0]);
      assertNoModelRun();
      // Retain the check evidence even if the later checkpoint scenario fails.
      assert(unregisteredCheck);
      writeSync(2, JSON.stringify({stage: 'registered-model-availability', caseId, sourceSha,
        withoutRegistration: unregisteredCheck, withRegistration: {verdict: check.report.verdict, runnable: check.report.runnable},
        providerIo: explanation.plan.provider_io, physicalStarts, tlsAttempts, posts, credentialReads, runs: 0, modelEntries: 0}) + '\n');
    }
    if (park) {
      async function parkRun(nonce: string) {
        const submissionRef = client.newSubmission({nonce});
        const run = await client.run(program, {submissionRef});
        const status = await run.wait({signal: AbortSignal.timeout(15000)});
        assert.equal(status.status, 'waiting_checkpoint');
        const {items} = await client.checkpoints({checkpointId: status.checkpoint!.id});
        assert.equal(items.length, 1);
        assert.equal(items[0].checkpointCid, status.checkpoint!.checkpoint_cid);
        assert.equal((items[0].subject as RunCheckpoint['subject']).runDefinitionCid, run.ref.runDefinitionCid);
        return {ref: run.ref, checkpoint: items[0], submissionRef};
      }
      const original = await parkRun('registered-checkpoint');
      reference = original.ref;
      await put(runFile, reference);
      await put(checkpointFile, original.checkpoint);
      await put(submissionFile, original.submissionRef);
      if (missingBinding) {
        const expires = await parkRun('registered-checkpoint-expiry');
        const expiryReference = expires.ref;
        expiryControl = {reference: expiryReference, checkpointIdentity: identityOf(expires.checkpoint as RunCheckpoint)};
        assert.notDeepEqual(expiryReference, reference);
        await put('expiry-run.json', expiryReference);
        await put('expiry-checkpoint.json', expires.checkpoint);
        await put('expiry-submission.json', expires.submissionRef);
      }
    } else {
      if (approve && changedRoute) {
        // A different registered route may replay the admission, not the approved work.
        const submissionRef = await read<SubmissionReference>(submissionFile);
        const replay = await client.run(program, {submissionRef});
        assert.deepEqual(replay.ref, reference);
        if (httpsRoute) {
          const other = structuredClone(program);
          other.stages[0].steps[0].values!.rows[0].text = 'different';
          await assert.rejects(client.run(other, {submissionRef}), error => {
            const attempt = getSubmissionAttempt(error);
            assert.equal(attempt?.kind, 'conflict');
            assert('submissionRef' in attempt);
            assert.deepEqual(attempt.submissionRef, submissionRef);
            intentConflict = attempt.reason;
            return (error as {code?: string}).code === 'SubmissionConflict' && intentConflict === 'intent';
          });
        }
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, reference);
        const prior = await replay.status();
        const original = await read<RunCheckpoint>(checkpointFile);
        assert.equal(prior.run_id, original.subject.runId);
        assert.equal(prior.status, 'waiting_checkpoint');
        assert.equal(prior.checkpoint?.checkpoint_cid, original.checkpointCid);
        assert.deepEqual([credentialReads, tlsAttempts, peerConnections, posts], [0, 0, 0, 0]);
      }
      const checkAdmission = async () => {
        const lookup = await client.lookupSubmission(await read<SubmissionReference>(submissionFile));
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, reference);
      };
      // After a lost acknowledgement the Host can refuse further requests.
      // Check the admitted ref before the fault, then use the committed originals.
      if (fault && !leaseExpired) await checkAdmission();
      const run = await client.attach(reference!);
      if (approve && missingBinding) {
        const checkpoint = await read<RunCheckpoint>(checkpointFile);
        const waiting = await run.status();
        assert.equal(waiting.status, 'waiting_checkpoint');
        assert.equal(waiting.checkpoint!.checkpoint_cid, checkpoint.checkpointCid);
        assert.equal(waiting.result_available, false);
        const resolved = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
          {signer: {...signer, sign: bytes => sign(null, bytes, key)}});
        assert.deepEqual(resolved.results.map(result => [result.status, result.status === 'invalid' ? result.reason : undefined]), [['invalid', 'InvalidResolution']]);
        terminalCause = 'InvalidResolution';
        const unchanged = await run.status();
        assert.equal(unchanged.status, 'waiting_checkpoint');
        assert.deepEqual(unchanged.control, waiting.control);
        assert.deepEqual(unchanged.checkpoint, waiting.checkpoint);
        assert.equal(unchanged.result_available, false);
        assert.deepEqual([credentialReads, tlsAttempts, peerConnections, posts], [0, 0, 0, 0]);
        const intactCheckpoint = await read<RunCheckpoint>('expiry-checkpoint.json');
        const wrongKey = generateKeyPairSync('ed25519').privateKey;
        const invalidProof = await client.resolveCheckpoints([{checkpoint: intactCheckpoint, decision: 'approved'}],
          {signer: {...signer, sign: bytes => sign(null, bytes, wrongKey)}});
        const [invalid] = invalidProof.results;
        assert.equal(invalid.status, 'invalid');
        assert.equal(invalid.reason, 'ResolutionAuthenticationFailed');
        invalidSignatureReason = invalid.reason;
        invalidSignatureTarget = identityOf(intactCheckpoint);
        assert.equal((await client.checkpoints({checkpointId: intactCheckpoint.checkpointId})).items.length, 1);
        const before = await run.status();
        assert.equal(before.status, 'waiting_checkpoint');
        const cancellation = await run.cancel({cancelId: 'missing-model-original', attemptId: 'missing-model-original',
          expectedRevision: before.control!.revision});
        assert.equal(cancellation.kind, 'accepted');
        const stopped = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
        assert.equal(stopped.status, 'cancelled');
        const {items} = await client.checkpoints({checkpointId: checkpoint.checkpointId});
        assert.deepEqual(items, []);
        missingOriginalExit = {trigger: 'cancel', status: stopped.status, checkpointListed: false};
      } else if (expire) {
        const checkpoint = await read<RunCheckpoint>(checkpointFile);
        const stopped = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
        assert.equal(stopped.status, 'cancelled');
        assert.equal(stopped.control!.cancellation_requested, false);
        const {items} = await client.checkpoints({checkpointId: checkpoint.checkpointId});
        assert.deepEqual(items, []);
        missingOriginalExit = {trigger: 'expire', status: stopped.status, checkpointListed: false};
      } else if (approve) {
        process.env.OPENAI_API_KEY = secret;
        const checkpoint = await read<RunCheckpoint>(checkpointFile);
        stoppedRunId = checkpoint.subject.runId;
        checkpointIdentity = identityOf(checkpoint);
        if (adopted) {
          const wrongKey = generateKeyPairSync('ed25519').privateKey;
          const rejected = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
            {signer: {...signer, sign: bytes => sign(null, bytes, wrongKey)}});
          assert.deepEqual(rejected.results.map(result => [result.status,
            result.status === 'invalid' ? result.reason : undefined]), [['invalid', 'ResolutionAuthenticationFailed']]);
          invalidSignatureReason = 'ResolutionAuthenticationFailed';
          assert.deepEqual([tlsAttempts, peerConnections, posts, credentialReads], [0, 0, 0, 0]);
          assert.equal((await run.status()).status, 'waiting_checkpoint');
        }
        if (dualRefusal) {
          const account = await read<{entries: {entry_id: string; outcome: string}[]}>('.state/source/account.json');
          const task = account.entries.filter(entry => entry.entry_id === 'registered-task-0');
          assert.equal(task.length, 1);
          assert.equal(task[0].outcome, 'delegate');
          task[0].outcome = 'deny';
          revokedInfer = Buffer.from(JSON.stringify(account));
        }
        approvalReference = reference;
        leaseDefinitionCid = reference!.runDefinitionCid;
        const resolved = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
          {signer: {...signer, sign: bytes => sign(null, bytes, key)}});
        assert.deepEqual(resolved.results.map(result => result.status), ['committed']);
        const signed = JSON.parse(resolved.signed[0].resolutionWire);
        assert.equal(signed.checkpoint_id, checkpoint.checkpointId);
        assert.equal(signed.checkpoint_cid, checkpoint.checkpointCid);
        assert.equal(signed.run_definition_cid, reference!.runDefinitionCid);
        assert.equal(signed.run_id, stoppedRunId);
        approval = {checkpointId: signed.checkpoint_id, checkpointCid: signed.checkpoint_cid,
          runId: signed.run_id, runDefinitionCid: signed.run_definition_cid};
        if (fault !== undefined) {
          waitingFor = fault;
          let timer: NodeJS.Timeout | undefined;
          try {
            await Promise.race([observed, new Promise<never>((_, reject) => {
              timer = setTimeout(() => reject(new Error('Missing committed ' + fault)), 10000);
            })]);
          } finally { clearTimeout(timer); }
          waitingFor = undefined;
        } else if (!rawDenied && !providerRefusal) {
          assert.equal((await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)})).status, 'succeeded');
        }
      }
      if (rawDenied || providerRefusal) {
        const checkpoint = await read<RunCheckpoint>(checkpointFile);
        const terminal = approve ? await run.wait({until: 'terminal', signal: AbortSignal.timeout(10000)}) : await run.status();
        terminalCause = terminal.terminal_error?.code;
        assert.equal(terminal.status, 'failed');
        assert.deepEqual([terminal.run_id, terminal.control?.physical_stop, terminal.result_available, terminalCause],
          [checkpoint.subject.runId, 'confirmed', false,
            providerRefusal ? 'ACTQL_E_RESUME_REVALIDATION_FAILED' : 'ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED']);
        if (providerUnavailable && approve) unavailableProviderTerminal = terminal.status;
        refusalJournal = {runId: terminal.run_id, revision: terminal.control!.revision, status: terminal.status,
          physicalStop: terminal.control!.physical_stop, resultAvailable: terminal.result_available};
      }
      if (!refused) {
        if (positiveHttps) {
          const terminal = await run.status();
          assert.equal(terminal.run_id, (await read<RunCheckpoint>(checkpointFile)).subject.runId);
          assert.equal(terminal.status, 'succeeded');
        }
        if (reportedRecovery) {
          assert.equal(phase, 'cold');
          // Observation alone does not take over the expired claim.
          const signal = AbortSignal.timeout(15000);
          const recovered = await run.reconcile({signal});
          const terminal = recovered.status === 'succeeded' ? recovered : await run.wait({until: 'terminal', signal});
          assert.equal(terminal.status, 'succeeded');
          assert.equal(terminal.run_id, (await read<RunCheckpoint>(checkpointFile)).subject.runId);
          assert.equal(terminal.control?.physical_stop, 'confirmed');
        }
        typedResult = await run.result('answer').all();
        assert.deepEqual(typedResult, reportedRecovery ? [{id: 'original-text', outcome: 'failed:truncated', value: null}]
          : [{id: 'original-text', outcome: 'ok', value: {answer: true}}]);
      }
      if (!fault) await checkAdmission();
    }
  } catch (error) {
    // close() can itself fail. Keep the preceding public observation without
    // another Host operation, journal open, or any request or response data.
    if (approve) {
      try {
        const code = error instanceof Error ? Object.getOwnPropertyDescriptor(error, 'code')?.value : undefined;
        const primary = ['ERR_ASSERTION', 'ResolutionUnknown', 'WaitTimeout', 'ClientHostFailure',
          'RunStateObservationUnavailable', 'ClientCleanupPending'].find(value => value === code) ?? 'other';
        writeSync(2, JSON.stringify({stage: 'before-checkpoint-close', primary, waitingFor,
          approvalVerified: approval !== undefined, credentialReads, tlsAttempts, peerConnections, posts}) + '\n');
      } catch { /* Diagnostic output must not replace the original failure. */ }
    }
    throw error;
  } finally {
    try { await client.close(); firstClose = 'closed'; }
    catch (cause) {
      if (lostAck !== 'entry' || (cause as {code?: string} | null)?.code !== 'ClientCleanupPending') throw cause;
      firstClose = (cause as {code: string}).code;
    } finally {
      if (leaseExpired || reportedRecovery || expire) {
        globalThis.Date = RealDate;
      }
    }
  }
  if (httpsRoute) await closeRemote();
  // The FD observer spawns lsof. Its independent process must not inherit the
  // synthetic provider key or inflate the selected transport's acquisition count.
  delete process.env.OPENAI_API_KEY;
  process.env = originalEnv;
  if (firstClose === 'closed') {
    scopedStateFd0 = observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0;
    assert.equal(scopedStateFd0, true);
  }
  await assertNoLegacyModelDatabases();
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  let attempts: {attempt_cid: string; state: 'SavedSuccess'}[] = [], settlement;
  let boundary;
  let reportedJournal: ReturnType<typeof readCombinedModelJournal>['journal'] | undefined;
  try {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    if (adopted) checkpointIdentity = identityOf(checkpoint);
    const index = journal.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'client_model_call_scopes' AND record_key = ?`).get(reference!.runDefinitionCid);
    assert(index?.body instanceof Uint8Array);
    assert.equal(index.body.byteLength, 142);
    assert.equal(Buffer.from(index.body).toString('utf8', 0, 71), checkpoint.requiredArtifact.cid);
    if (reportedRecovery && phase === 'cold') {
      ({journal: reportedJournal, registeredEvidence, settlement} = reportedSettlement(reference!));
      assert.equal(reportedJournal.runId, checkpoint.subject.runId);
    } else if (!park && (changedRoute || providerUnavailable || rawDenied)) {
      const row = journal.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(reference!.runDefinitionCid);
      assert(row?.body instanceof Uint8Array);
      const saved = JSON.parse(JSON.parse(Buffer.from(row.body).toString('utf8')).checkpoint);
      const resolution = JSON.parse(saved.verified_wire).resolution;

      assert.deepEqual([resolution.decision, resolution.checkpoint_cid, resolution.run_id,
        resolution.run_definition_cid, resolution.resolution_cid],
      ['approved', checkpoint.checkpointCid, checkpoint.subject.runId, reference!.runDefinitionCid, saved.resolution_cid]);
      if (!rawDenied) {
        const state = JSON.parse(saved.state);
        assert.deepEqual([JSON.parse(saved.resume_intent).state, state.run_id, state.status, state.result_available,
          state.terminal_error.code], ['completed', checkpoint.subject.runId, 'failed', false, terminalCause]);
      }
      assertNoModelEntries(journal);
      registeredEvidence = adoptedRegisteredEvidence(resolve('.state'), reference!.runDefinitionCid);
      assert.deepEqual(registeredEvidence, []);
    } else if (approve && fault) {
      assert(claimed);
      assert.deepEqual(readClaim(journal, reference!.runDefinitionCid), claimed);
      const checkpointRow = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
      assert(checkpointRow?.body instanceof Uint8Array);
      const saved = JSON.parse(JSON.parse(Buffer.from(checkpointRow.body).toString('utf8')).checkpoint);
      const resolution = JSON.parse(saved.verified_wire).resolution;
      assert.deepEqual([resolution.decision, resolution.checkpoint_cid, resolution.run_id, resolution.resolution_cid],
        ['approved', checkpoint.checkpointCid, checkpoint.subject.runId, saved.resolution_cid]);
      if (fault !== 'entry') assertNoModelEntries(journal);
      else {
        assert(entryDigest);
        assert.equal(entryOriginal(journal), entryDigest);
        for (const [namespace, count] of [['client_model_call_ordinals', 1], ['client_model_call_settlements', 0]] as const) {
          assert.equal(journal.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?').get(namespace)?.n, count);
        }
      }
      const state = failedProviderObservation(reference!);
      assert(!state.unavailable);
      boundary = {pendingRevision, claimRevision: claimed.revision, generation: claimed.generation,
        expiredAtClaimDeadline: advancedTime === claimed.lease_expires_ms, lostAck, state};
    } else if (missingBinding) {
      assertNoModelEntries(journal);
      if (adopted) {
        registeredEvidence = adoptedRegisteredEvidence(resolve('.state'), reference!.runDefinitionCid);
        assert.deepEqual(registeredEvidence, []);
      }
    } else if (adopted) {
      registeredEvidence = adoptedRegisteredEvidence(resolve('.state'), reference!.runDefinitionCid);
      assert.equal(registeredEvidence.length, park ? 0 : 1);
      if (!park) {
        const [saved] = registeredEvidence;
        assert.equal(saved.state, 'SavedSuccess');
        assert.deepEqual([saved.modelTaskCid, saved.providerId], [taskCid, providerId]);
        const row = journal.prepare(`SELECT body FROM actql_records
          WHERE namespace = 'client_model_call_originals' AND record_key = ?`).get(saved.attemptCid);
        assert(row?.body instanceof Uint8Array);
        const {authority} = JSON.parse(Buffer.from(row.body).toString('utf8'));
        const bound = JSON.parse(authority);
        assert.deepEqual([bound.resource, bound.model_task_cid, bound.answering_authority],
          [taskCid, taskCid, signer.reviewerId]);
        attempts = [{attempt_cid: saved.attemptCid, state: 'SavedSuccess'}];
        settlement = {attemptCid: saved.attemptCid, slotCid: saved.slotCid};
      }
    }
  } finally { journal.close(); }
  if (phase === 'cold' && (positiveCheckpoint || providerRefusal)) {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    const reviewCid = adopted ? checkpoint.checkpointCid : undefined;
    const saved = observeModelOriginals(reference!, reviewCid);
    assert(saved.keys.length > 0);
    if (adopted) {
      assert.deepEqual(saved.keys, [checkpoint.checkpointCid]);
      assert(saved.reservation && Number(saved.reservation.reserved_bytes) > 0 && Number(saved.reservation.reserved_objects) > 0);
    }
    const paths = adopted ? [] : saved.keys.map(key =>
      '.state/checkpoints/private-store/' + key.replace(':', '-'));
    for (const path of paths) await access(path);
    installFixtureClock();
    try {
      for (const offset of [-1, 0]) {
        advancedTime = Date.parse(saved.deleteBy) + offset;
        const reopened = await openClient();
        try {
          if (offset < 0) {
            await pause(50);
            assert.deepEqual(observeModelOriginals(reference!, reviewCid), saved);
          } else {
            const timeout = realNow() + 10_000;
            while (realNow() < timeout) {
              const retained = observeModelOriginals(reference!, reviewCid);
              if (!retained.keys.length && retained.reservation === undefined) break;
              await pause(20);
            }
            assert.deepEqual(observeModelOriginals(reference!, reviewCid), {...saved, keys: [], reservation: undefined});
            for (const path of paths) await assert.rejects(access(path), {code: 'ENOENT'});
            if (adopted) reviewRetired = true;
          }
        } finally {
          await reopened.close();
          if (httpsRoute) await closeRemote();
        }
      }
    } finally {globalThis.Date = RealDate;}
    assert.equal(observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0, true);
  }
  assert.deepEqual([tlsAttempts, peerConnections, posts], positiveSend ? [1, 1, 1] : [0, 0, 0]);
  assert.equal(credentialReads, positiveSend ? 1 : 0);
  if (changedRoute || providerUnavailable) {
    originalInputFingerprint = fingerprintFixtureCombinedModelInput(reference!);
    if (!park) assert.equal(originalInputFingerprint, intactOnReopen);
  }
  assert.deepEqual(Object.values(usageCounts), [0, 0, 0]);
  if (missingBindingEvidence !== undefined) {
    verifyFixtureCombinedModelInputStillAbsent(reference!, missingBindingEvidence);
  }
  console.log(JSON.stringify({caseId, phase, reference, pid: process.pid,
    adapter, lock, sdk, firstClose, scopedStateFd0, taskCid, terminalCause, approval,
    attempts, settlement, typedResult, usageCounts, registeredEvidence, credentialReads, tlsAttempts, peerConnections, posts,
    ...(adopted ? {enteredBeforeSend: resourceCutBeforeSend, checkpointIdentity, reviewRetired} : {resourceCutBeforeSend}),
    legacyDatabaseOpens: 0, boundary, missingOriginalExit, expiryControl, invalidSignatureTarget, invalidSignatureReason, originalInputFingerprint,
    ...(httpsRoute ? {intentConflict} : {}),
    ...(dualRefusal ? {readRevokedInfer} : {}),
    ...(changedRoute || providerUnavailable ? {activeSelector, resolvedModel, unavailableProviderTerminal} : {}),
    ...(refusalJournal === undefined ? {} : {journal: refusalJournal}),
    ...(reportedJournal === undefined ? {} : {journal: reportedJournal}),
    ...(missingBindingEvidence === undefined ? {} : {missingBindingEvidence})}));
} finally {
  delete process.env.OPENAI_API_KEY;
  process.env = originalEnv;
  tls.connect = originalConnect;
  databasePrototype.exec = realExec;
  stopObservingOpens();
  if (remote) await closeRemote();
  if (peer) {
    peer.closeAllConnections();
    await new Promise(resolve => peer!.close(resolve));
  }
}
