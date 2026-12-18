import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {writeSync} from 'node:fs';
import {access, readdir, readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import type {AddressInfo} from 'node:net';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as pause} from 'node:timers/promises';
import tls from 'node:tls';
import {open, type CheckpointSummary, type EmbeddedHostInstallation, type InstalledModelSdkRegistration, type RunReference} from '@actql/node';
import {createRegisteredSdkProvider} from '@actql/provider-ai-sdk';
import {observeOwnScopedStateFds} from './conformance.mjs';
import {adoptedRegisteredEvidence} from './adopted-registered-model-evidence.fixture.mjs';
import {assertNoLegacyModelDatabases, modelJournalPath, observeLegacyModelDatabaseOpens, readCombinedModelJournal,
  readConfirmedModelResourceCut, fingerprintFixtureCombinedModelInput, omitFixtureCombinedModelInput, verifyFixtureCombinedModelInputStillAbsent} from './model-resource-cut.fixture.mjs';

type FixtureJsonPath = Parameters<typeof readFile>[0];
type SubmissionReference = ReturnType<Awaited<ReturnType<typeof open>>['newSubmission']>;
type RunCheckpoint = CheckpointSummary & {subject: Extract<CheckpointSummary['subject'], {kind: 'run_unit'}>};
type UsageSink = NonNullable<EmbeddedHostInstallation['inferEvidence']>;
type BoundEvent = {name: string; code?: string; primaryCode?: string; issueTag?: number; nestedIssueTag?: number; ref?: RunReference};
type CapturedUsage = Readonly<{wires: Readonly<{usage: string}>; attemptCid: string;
  original: Readonly<{modelCallSlotCid: string; captureBundleCid: string}>}>;
type ConnectModelTls = (options: tls.ConnectionOptions, callback?: () => void) => tls.TLSSocket;

const [phase, caseId, adoptedProvisioner, sourceSha] = process.argv.slice(2);
const adopted = adoptedProvisioner !== undefined;
const park = phase === caseId, approve = phase === 'approve', expire = phase === 'expire';
assert(park || approve || expire || phase === 'cold');
if (adopted) assert(caseId === 'registered-checkpoint' && sourceSha);
assert.equal(process.env.OPENAI_API_KEY, undefined);
const rawDenied = caseId === 'registered-checkpoint-raw-denied';
const changedRoute = caseId === 'registered-checkpoint-changed-route';
const providerUnavailable = caseId === 'registered-checkpoint-provider-unavailable';
const missingBinding = caseId === 'registered-checkpoint-missing-binding';
assert(!expire || missingBinding);
const leaseExpired = caseId === 'registered-checkpoint-stale-lease';
const reportedRecovery = caseId === 'registered-checkpoint-reported-response-recovery';
const lostCut = caseId === 'registered-checkpoint-link-ack-lost' ? {phase: 'ready', revision: 0}
  : caseId === 'registered-checkpoint-invalidation-ack-lost' ? {phase: 'confirmed', revision: 3}
  : undefined;
assert(caseId === 'registered-checkpoint' || rawDenied || changedRoute || providerUnavailable || missingBinding || leaseExpired ||
  lostCut !== undefined || reportedRecovery);
assert(phase !== 'cold' || caseId === 'registered-checkpoint' || reportedRecovery);
const refused = rawDenied || changedRoute || providerUnavailable || missingBinding || leaseExpired || lostCut !== undefined;
const positiveSend = approve && !refused;
const put = (file: string, value: unknown) => writeFile(file, JSON.stringify(value), {mode: 0o600, flag: 'wx'});
const read = async <Value,>(file: FixtureJsonPath): Promise<Value> => JSON.parse(await readFile(file, 'utf8')) as Value;
const sha256 = (bytes: Buffer): `sha256:${string}` => ('sha256:' + createHash('sha256').update(bytes).digest('hex')) as `sha256:${string}`;
const cidFormat = /^sha256:[0-9a-f]{64}$/u;

// The installed Usage sink supplies the semantic Raw CID. This diagnostic
// checks the single retained encrypted holding without opening a Raw reader.
async function readRawHolding(manifestCid: string) {
  const root = '.state/publication';
  const holdings = await readdir(root + '/physical-holdings');
  assert(holdings.length <= 32);
  const candidates = [];
  for (const name of holdings) {
    const holding = await read<{manifest_cid: string; namespace: string; holding_cid: string;
      objects: {cid: string; byte_count: number}[]}>(root + '/physical-holdings/' + name);
    if (holding.manifest_cid !== manifestCid) continue;
    assert.equal(holding.namespace, 'publication-private');
    assert.match(holding.holding_cid, cidFormat);
    assert.equal(name, holding.holding_cid.slice(7) + '.json');
    candidates.push(holding);
  }
  assert.equal(candidates.length, 1);
  const [raw] = candidates;
  assert.equal(raw.objects.length, 2);
  for (const {cid, byte_count: extent} of raw.objects) {
    assert.match(cid, cidFormat);
    assert(Number.isSafeInteger(extent) && extent > 0 && extent <= 16384);
    const encrypted = await readFile(root + '/objects/' + cid.slice(7));
    assert.equal(encrypted.byteLength, extent);
    assert.equal(sha256(encrypted), cid);
  }
  return raw;
}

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
    return {deleteBy, run: sha256(Buffer.from(run.body)), keys};
  } finally {database.close();}
}
const providerId = 'models/http', task = 'model-task:first', selector = 'fixture-selector';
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
const activeSelector = approve && providerUnavailable ? 'replacement-selector' : selector;
const resolvedModel = approve && (changedRoute || providerUnavailable) ? 'replacement-chat' : 'fixture-chat';
const routes = Object.freeze([Object.freeze({selector: activeSelector, modelId: resolvedModel, apiMode: 'chat_completions', endpoint,
  structuredCapability: Object.freeze({operation: 'structured_generate', adapter: 'supported', model: 'supported'}),
  providerOptions: Object.freeze({store: false, strictJsonSchema: true}),
  credential: Object.freeze({reference: 'OPENAI_API_KEY', header: 'authorization'})})]);
const modelSdkRegistrations: readonly InstalledModelSdkRegistration[] = Object.freeze([Object.freeze({providerId, defaultSelector: activeSelector, routes,
  adapter, lock, sdk: Object.freeze({...sdk, exportName: 'createOpenAI'})})]);
if (park) {
  if (!adopted) {
    await put('actql.config.json', {version: 'actql-config/0.1', model_tasks: './model-tasks.json'});
    await put('model-tasks.json', {version: 'actql-model-tasks/0.1', tasks: {[task]: './task.json'},
      providers: {[providerId]: {type: 'openai', api_key_env: 'OPENAI_API_KEY'}}, default_provider: providerId});
    await put('task.json', {task, instructions: 'Return the exact boolean.',
      input: {text: 'string'}, output: {answer: 'boolean'}, limits: {max_items: 2, max_output_tokens: 100}});
    const pair = generateKeyPairSync('ed25519');
    await writeFile('operator-private.fixture', pair.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600, flag: 'wx'});
    await writeFile('operator-public.fixture', pair.publicKey.export({type: 'spki', format: 'pem'}), {mode: 0o600, flag: 'wx'});
  }
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'project.key', '-out', 'project.crt',
    '-days', '1', '-subj', '/CN=api.openai.com', '-addext', 'subjectAltName=DNS:api.openai.com'], {stdio: 'ignore'});
  if (adopted) {
    await put('adopted-model-project.json', {resultNames: ['answer'], handling, tasks: [{
      task, provider: providerId, selector, providerKind: 'openai', credential: 'OPENAI_API_KEY',
      endpoint, apiMode: 'chat_completions', adapterCid: adapter.cid,
      sdk: {packageName: sdk.packageName, version: sdk.version, lockCid: lock.cid},
      instructions: 'Return the exact boolean.', input: {text: 'string'}, output: {answer: 'boolean'},
    }]});
    execFileSync(process.execPath, [adoptedProvisioner!, resolve('.state'), resolve('project.crt'), sourceSha!,
      resolve('adopted-model-project.json')], {timeout: 30000, stdio: 'pipe'});
  }
}
const secret = 'registered-checkpoint-synthetic-key';
let tlsAttempts = 0, posts = 0, credentialReads = 0, peerConnections = 0;
let resourceCutBeforeSend = false;
let peer: Server | undefined;
const originalEnv = process.env, originalConnect = tls.connect;
let claimAtParkedCommit: ReturnType<typeof readClaim> | undefined, advancedTime: number | undefined, terminalCause: string | undefined, firstClose = 'unobserved';
let approval, scopedStateFd0, typedResult, usageEvidence;
let registeredEvidence: ReturnType<typeof adoptedRegisteredEvidence> | undefined;
let postedContentCid: string | undefined;
let checkpointIdentity: {checkpointId: string; checkpointCid: string; runId: string; runDefinitionCid: string} | undefined;
let reviewRetired: boolean | undefined;
let expiryReference: RunReference | undefined;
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
      return property === 'now' ? () => advancedTime ?? realNow() : Reflect.get(target, property, receiver);
    },
  });
}
const readClaim = (database: DatabaseSync, definitionCid: string) => {
  const row = database.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(definitionCid);
  assert(row?.body instanceof Uint8Array);
  const checkpoint = JSON.parse(Buffer.from(row.body).toString('utf8')).checkpoint;
  const intent = (typeof checkpoint === 'string' ? JSON.parse(checkpoint) : checkpoint).resume_intent;
  const lease = typeof intent === 'string' ? JSON.parse(intent) : intent;
  assert.equal(lease.state, 'claimed');
  return {generation: Number(lease.generation), lease_expires_ms: Number(lease.lease_expires_ms)};
};
const databasePrototype = DatabaseSync.prototype;
const realExec = databasePrototype.exec;
const stopObservingOpens = observeLegacyModelDatabaseOpens();
let stoppedRunId: string | undefined;
let leaseDefinitionCid: string | undefined;
let approvalReference: RunReference | undefined;
let lostCutCommit: {revision: number; phase: string; operationId: string} | undefined;
function stopAfterReportedSettlement(database: DatabaseSync, ref: RunReference) {
  const original = database.prepare(`SELECT record_key FROM actql_records
    WHERE namespace = 'client_model_call_settlements' LIMIT 2`).all();
  if (original.length === 0) return;
  const {journal} = readCombinedModelJournal(ref, 'SavedFailure');
  assert.deepEqual(original.map(row => row.record_key), [journal.attemptCid]);
  assert.equal(journal.runId, stoppedRunId);
  assert.deepEqual([tlsAttempts, peerConnections, posts], [1, 1, 1]);
  assert.equal(resourceCutBeforeSend, true);
  stopObservingOpens();
  writeSync(1, JSON.stringify({caseId, phase, reference: ref, pid: process.pid, adapter, lock, sdk, taskCid,
    legacyDatabaseOpens: 0, stoppedAfterSettlement: true, journal, tlsAttempts, peerConnections, posts}) + '\n');
  // Exit from the COMMIT hook before the Run can publish or return its lease.
  process.exit(0);
}
if (approve && (leaseExpired || lostCut !== undefined || reportedRecovery)) {
  // The Store captures exec when it opens. Arm only after locating the Run.
  databasePrototype.exec = function (sql) {
    realExec.call(this, sql);
    if (sql !== 'COMMIT' || leaseDefinitionCid === undefined || advancedTime !== undefined || lostCutCommit !== undefined ||
        this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() === undefined) return;
    if (reportedRecovery) return stopAfterReportedSettlement(this, approvalReference!);
    if (lostCut !== undefined) {
      const row = this.prepare(`SELECT body FROM actql_records
        WHERE namespace = 'client_model_resource_cut' AND length(record_key) = 143 AND revision = ? LIMIT 1`).get(lostCut.revision);
      if (row === undefined) return;
      assert(row.body instanceof Uint8Array);
      const cut = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.equal(cut.phase, lostCut.phase);
      assert.deepEqual([cut.identity.runId, cut.identity.runDefinitionCid], [stoppedRunId, leaseDefinitionCid]);
      lostCutCommit = {...lostCut, operationId: cut.operation_id};
      throw Object.assign(new Error('FixtureModelCutCommitResponseLost'), {code: 'FixtureModelCutCommitResponseLost'});
    }
    const saved = this.prepare(`SELECT 1 AS saved FROM actql_records
      WHERE namespace = 'client_model_resource_cut' AND length(record_key) = 215 AND revision = 0 LIMIT 1`).get();
    if (saved === undefined) return;
    claimAtParkedCommit = readClaim(this, leaseDefinitionCid);
    assert(claimAtParkedCommit.lease_expires_ms > realNow());
    advancedTime = claimAtParkedCommit.lease_expires_ms;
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
      postedContentCid = sha256(Buffer.from(bodyWire));
      response.end(bodyWire);
    });
    peer.on('connection', () => {peerConnections++;});
    peer.listen(0, '127.0.0.1');
    await new Promise(resolve => peer!.once('listening', resolve));
  }
  tls.connect = ((options: tls.ConnectionOptions, ...args: [callback?: () => void]) => {
    assert(positiveSend);
    assert.equal(++tlsAttempts, 1);
    assert.equal(options.host, 'api.openai.com');
    assert.equal(options.servername, 'api.openai.com');
    assert.equal(Number(options.port), 443);
    assert.notEqual(options.rejectUnauthorized, false);
    return (originalConnect as ConnectModelTls).call(tls,
      {...options, host: '127.0.0.1', port: (peer!.address() as AddressInfo).port}, ...args);
  }) as typeof tls.connect;
  const permission = (entry_id: string, outcome: 'delegate' | 'allow' | 'deny', operations: string[]) => ({entry_id, outcome, principal: {all: true},
    connection: {all: true}, resource: {all: true}, operation: {any_of: operations}, exclusions: []});
  const events: BoundEvent[] = [];
  async function waitForEvent(name: string) {
    const end = realNow() + 10000;
    for (let event; realNow() < end;) {
      event = events.find(event => event.name === name);
      if (event !== undefined) return event;
      await pause(20);
    }
    assert.fail(JSON.stringify({name, events}));
  }
  const signer = adopted
    ? {keyId: 'registered-model-reviewer-key', reviewerId: 'registered-model-reviewer'}
    : {keyId: 'http-reviewer', reviewerId: 'http-reviewer'};
  const key = await readFile(adopted ? '.state/source/' + signer.keyId + '.pem' : 'operator-private.fixture', 'utf8');
  const authorization = adopted ? undefined : {hostKey: {keyId: 'http-host', privateKey: key},
    reviewers: [{keyId: 'http-reviewer', reviewerId: 'http-reviewer', principalId: userInfo().username,
      publicKey: await readFile('operator-public.fixture', 'utf8')}],
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1', account_id: 'http-fixture',
      entries: [permission('fixture-delegate', 'delegate', ['infer']), permission('fixture-only', 'allow', ['read', 'write']),
        {...permission('fixture-raw', rawDenied ? 'deny' : 'allow', ['model_raw_capture']), principal: {any_of: [userInfo().username]},
          connection: {any_of: [providerId]}, resource: {any_of: [taskCid]}}]}),
    observe(name: string, detail?: Omit<BoundEvent, 'name'>) {events.push({name, code: detail?.code, primaryCode: detail?.primaryCode,
      issueTag: detail?.issueTag, nestedIssueTag: detail?.nestedIssueTag,
      ...(name === 'model_resume_failed' ? {ref: detail?.ref} : {})});}};
  const dataHandlingContractWire = JSON.stringify(handling);
  const modelTransport = () => createRegisteredSdkProvider({providerId, dataHandlingContractWire,
    generation: {temperature: 0, topP: 1, maxOutputTokens: 100},
    transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 1000},
    budget: {maxCalls: 2n, maxRows: 2, maxTokens: 1000n, maxCostUnits: 100000n, maxDurationMs: 1000n},
    observeEgress: () => ({classification: 'public', region: 'global', providerRetention: true, trainingUse: false})});
  const runFile = expire ? 'expiry-run.json' : 'run-0.json';
  const checkpointFile = expire ? 'expiry-checkpoint.json' : 'checkpoint.json';
  const submissionFile = expire ? 'expiry-submission.json' : 'submission-0.json';
  let reference = park ? undefined : await read<RunReference>(runFile);
  if (expire) expiryReference = reference;
  if (reportedRecovery && phase === 'cold') {
    const saved = new DatabaseSync(modelJournalPath, {readOnly: true});
    try { advancedTime = readClaim(saved, reference!.runDefinitionCid).lease_expires_ms + 1; }
    finally { saved.close(); }
    installFixtureClock();
  }
  const missingBindingEvidence = !park && missingBinding ? omitFixtureCombinedModelInput(reference!) : undefined;
  const intactOnReopen = approve && providerUnavailable ? fingerprintFixtureCombinedModelInput(reference!) : undefined;
  if (expire) {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    advancedTime = Date.parse(checkpoint.expiresAt) + 1;
    installFixtureClock();
  }
  const subject = () => ({runDefinitionCid: reference!.runDefinitionCid, authorityScopeCid: reference!.authorityScopeCid});
  const resultDataPolicy = {kind: 'data_policy' as const,
    wire: '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}',
    cid: 'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563'};
  const inferEvidence: UsageSink = {kind: 'usage', target: 'inferred', destination: 'local:checkpoint-usage', maxBytes: 4096,
    authorizeCapture(binding) {
      usageCounts.authorize++;
      assert.equal(binding.kind, 'usage');
      assert.equal(binding.target, 'inferred');
      assert.equal(binding.destination, 'local:checkpoint-usage');
      assert.deepEqual(binding.policy, resultDataPolicy);
      assert.deepEqual(binding.subject, subject());
      return true;
    },
    sink: {
      async capture(binding) {
        usageCounts.capture++;
        assert.deepEqual(Object.keys((binding as CapturedUsage).wires), ['usage']);
        assert(Buffer.byteLength((binding as CapturedUsage).wires.usage) <= 4096);
        const usage = JSON.parse((binding as CapturedUsage).wires.usage);
        assert.deepEqual(Object.keys(usage), ['input_tokens', 'invocation_evidence_cid', 'model_call_slot_cid',
          'model_task_contract_cid', 'observation_origin', 'output_tokens', 'raw_response_artifact_cid']);
        assert.deepEqual([usage.input_tokens, usage.output_tokens, usage.observation_origin], [2, 3, 'reported']);
        assert.equal(usage.model_task_contract_cid, taskCid);
        assert.equal(usage.model_call_slot_cid, (binding as CapturedUsage).original.modelCallSlotCid);
        for (const cid of [usage.invocation_evidence_cid, usage.raw_response_artifact_cid,
          (binding as CapturedUsage).original.captureBundleCid, (binding as CapturedUsage).attemptCid]) assert.match(cid, cidFormat);
        await put('usage.json', {usage, attemptCid: (binding as CapturedUsage).attemptCid, captureBundleCid: (binding as CapturedUsage).original.captureBundleCid});
        return {status: 'complete'};
      },
      async record(receipt) {
        usageCounts.record++;
        assert.deepEqual(receipt.subject, subject());
        assert.equal(receipt.target, 'inferred');
        assert(Buffer.byteLength(JSON.stringify(receipt)) <= 4096);
        await put('usage-receipt.json', receipt);
      },
    }};
  const openClient = () => open({stateDir: '.state', installation: {
    modelSdkRegistrations, llm: {transport: modelTransport()},
    ...(adopted ? {} : {authorization, resultDataPolicy, inferEvidence}),
  }});
  const client = await openClient();
  try {
    assert.equal(credentialReads, 0);
    if (park) {
      const program = {version: 'actql/0.1', id: 'normal-text',
        stages: [{id: 'main', inputs: {}, steps: [
          {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: false}},
            rows: [{id: 'original-text', text: 'first'}]}, as: 'input'},
          {assert_rows: {unique_by: ['id']}, as: 'unique'},
          {infer: {contract: task, key: 'id', input: {text: {field: 'text'}}}, as: 'inferred'}],
          results: {answer: {from: 'inferred', fields: ['id', 'outcome', 'value']}}}],
        results: {answer: {from: {stage: 'main', result: 'answer'}}}};
      async function parkRun(nonce: string) {
        const submissionRef = client.newSubmission({nonce});
        const run = await client.start(program, {submissionRef});
        const status = await run.wait({signal: AbortSignal.timeout(15000)});
        assert.equal(status.status, 'waiting_checkpoint', JSON.stringify(events));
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
        expiryReference = expires.ref;
        assert.notDeepEqual(expiryReference, reference);
        await put('expiry-run.json', expiryReference);
        await put('expiry-checkpoint.json', expires.checkpoint);
        await put('expiry-submission.json', expires.submissionRef);
      }
    } else {
      const run = await client.attach(reference!);
      if (approve && missingBinding) {
        const checkpoint = await read<RunCheckpoint>(checkpointFile);
        const resolved = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
          {signer: {...signer, sign: bytes => sign(null, bytes, key)}});
        assert.deepEqual(resolved.results.map(result => [result.status, result.status === 'invalid' ? result.reason : undefined]), [['invalid', 'InvalidResolution']]);
        terminalCause = 'InvalidResolution';
        const intactCheckpoint = await read<RunCheckpoint>('expiry-checkpoint.json');
        const wrongKey = generateKeyPairSync('ed25519').privateKey;
        const invalidProof = await client.resolveCheckpoints([{checkpoint: intactCheckpoint, decision: 'approved'}],
          {signer: {keyId: 'http-reviewer', reviewerId: 'http-reviewer', sign: bytes => sign(null, bytes, wrongKey)}});
        const [invalid] = invalidProof.results;
        assert.equal(invalid.status, 'invalid');
        assert.equal(invalid.reason, 'ResolutionAuthenticationFailed');
        invalidSignatureReason = invalid.reason;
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
        if (leaseExpired) {
          // Advance only after the parked state's reference is durable. The
          // claim's recorded generation and expiry stay unchanged.
          installFixtureClock();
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
        if (leaseExpired || lostCut !== undefined) {
          const failure = await waitForEvent('dispatch_failed');
          terminalCause = failure.primaryCode;
          if (leaseExpired) {
            assert(claimAtParkedCommit);
            assert.equal(terminalCause, 'ResumeClaimStale', JSON.stringify(events));
          } else {
            assert(lostCutCommit);
            assert.equal(terminalCause, 'ModelOriginalCurrentCutOutcomeUnknown', JSON.stringify(events));
          }
        } else if (changedRoute || providerUnavailable) {
          const failure = await waitForEvent('model_resume_failed');
          terminalCause = failure.code;
          assert.equal(terminalCause, providerUnavailable
            ? 'ClientModelProviderSelectionUnavailable' : 'ClientModelProviderSelectionChanged');
          assert.deepEqual(failure.ref, reference);
          const terminal = await run.status();
          assert.equal(terminal.status, 'failed');
          if (providerUnavailable) unavailableProviderTerminal = terminal.status;
        } else if (rawDenied) {
          const failure = await waitForEvent('dispatch_failed');
          terminalCause = failure.primaryCode;
          assert.equal(terminalCause, 'MoonBitHostFailure', JSON.stringify(events));
          assert.deepEqual([failure.issueTag, failure.nestedIssueTag], [5, 1]);
        } else {
          assert.equal((await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)})).status, 'succeeded',
            JSON.stringify(events));
        }
      }
      if (!refused) {
        if (reportedRecovery) {
          assert.equal(phase, 'cold');
          assert.equal((await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)})).status, 'succeeded',
            JSON.stringify(events));
        }
        typedResult = await run.result('answer').all();
        assert.deepEqual(typedResult, reportedRecovery ? [{id: 'original-text', outcome: 'failed:truncated', value: null}]
          : [{id: 'original-text', outcome: 'ok', value: {answer: true}}]);
      }
      if (!leaseExpired) {
        const lookup = await client.lookupSubmission(await read<SubmissionReference>(submissionFile));
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, reference);
      }
    }
  } finally {
    try { await client.close(); firstClose = 'closed'; }
    catch (cause) {
      const parked = approve && (terminalCause === 'ResumeClaimStale' || terminalCause === 'ModelOriginalCurrentCutOutcomeUnknown');
      if (!parked || (cause as {code?: string} | null)?.code !== 'ClientCleanupPending') throw cause;
      firstClose = (cause as {code: string}).code;
    } finally {
      if (leaseExpired || reportedRecovery || expire) {
        globalThis.Date = RealDate;
      }
    }
  }
  // The FD observer spawns lsof. Its independent process must not inherit the
  // synthetic provider key or inflate the selected transport's acquisition count.
  delete process.env.OPENAI_API_KEY;
  process.env = originalEnv;
  const {openStoreOwnerLease} = await import(new URL('./adapters/store-local/publication-store-ownership.mjs',
    import.meta.resolve('@actql/local-node')).href);
  const openStoreLock = () => openStoreOwnerLease(resolve('.state/publication'));
  if (approve && (leaseExpired || lostCut !== undefined)) {
    assert.equal(firstClose, 'ClientCleanupPending');
    assert.throws(() => openStoreLock().close(), {code: 'PublicationStoreBusy'});
  } else {
    scopedStateFd0 = observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0;
    assert.equal(scopedStateFd0, true);
    if (!adopted) assert.equal(openStoreLock().close(), true);
  }
  await assertNoLegacyModelDatabases();
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  let attempts: {attempt_cid: string; state: 'SavedSuccess'}[] = [], settlement;
  let reportedJournal: ReturnType<typeof readCombinedModelJournal>['journal'] | undefined;
  try {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    if (adopted) checkpointIdentity = {checkpointId: checkpoint.checkpointId, checkpointCid: checkpoint.checkpointCid,
      runId: checkpoint.subject.runId, runDefinitionCid: checkpoint.subject.runDefinitionCid};
    const index = journal.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'client_model_call_scopes' AND record_key = ?`).get(reference!.runDefinitionCid);
    assert(index?.body instanceof Uint8Array);
    assert.equal(index.body.byteLength, 142);
    assert.equal(Buffer.from(index.body).toString('utf8', 0, 71), checkpoint.requiredArtifact.cid);
    if (adopted) {
      registeredEvidence = adoptedRegisteredEvidence(resolve('.state'), reference!.runDefinitionCid);
      assert.equal(registeredEvidence.length, park ? 0 : 1);
      if (!park) {
        const [saved] = registeredEvidence;
        assert('contentCid' in saved);
        assert.deepEqual([saved.modelTaskCid, saved.providerId, saved.tokens], [taskCid, providerId, [2, 3]]);
        if (approve) assert.equal(saved.contentCid, postedContentCid);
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
    } else if (park || refused) {
      const entered = journal.prepare(`SELECT 1 FROM actql_records WHERE namespace = 'client_model_call_ordinals'
        AND record_key = ?`).get(checkpoint.requiredArtifact.cid + ':0');
      assert.equal(entered, undefined);
    } else if (reportedRecovery) {
      reportedJournal = readCombinedModelJournal(reference!, 'SavedFailure').journal;
      assert.equal(reportedJournal.runId, checkpoint.subject.runId);
    } else {
      const {journal: {attemptCid, slotCid, runId}, settlementEvidence: evidence} =
        readCombinedModelJournal(reference!, 'SavedSuccess');
      assert.equal(runId, checkpoint.subject.runId);
      const row = journal.prepare(`SELECT body FROM actql_records
        WHERE namespace = 'client_model_call_originals' AND record_key = ?`).get(attemptCid);
      assert(row?.body instanceof Uint8Array);
      const {authority, request_scope_cid} = JSON.parse(Buffer.from(row.body).toString('utf8'));
      const admitted = JSON.parse(authority);
      assert.deepEqual([admitted.resource, admitted.model_task_cid, admitted.answering_authority], [taskCid, taskCid, 'http-reviewer']);
      const run = journal.prepare(`SELECT body FROM actql_records
        WHERE namespace = 'client_runs' AND record_key = ?`).get(request_scope_cid);
      assert(run?.body instanceof Uint8Array);
      const closed = JSON.parse(JSON.parse(Buffer.from(run.body).toString('utf8')).checkpoint);
      assert.equal(JSON.parse(closed.checkpoint).checkpoint_cid, checkpoint.checkpointCid);
      assert(evidence);
      for (const role of ['model_call_attempt', 'model_attempt_accounting', 'model_attempt_outcome',
        'model_dispatch_authority', 'model_slot_capture', 'model_capture_bundle']) {
        const leaf = evidence[role];
        assert.match(leaf.cid, /^sha256:[0-9a-f]{64}$/u);
        assert.match(leaf.holdingCid, /^sha256:[0-9a-f]{64}$/u);
        assert.notEqual(leaf.cid, leaf.holdingCid);
      }
      attempts = [{attempt_cid: attemptCid, state: 'SavedSuccess'}];
      settlement = {attemptCid, slotCid, evidence};
      const saved = await read<{attemptCid: string; captureBundleCid: string; usage: {
        model_call_slot_cid: string; input_tokens: number; output_tokens: number;
        observation_origin: string; model_task_contract_cid: string; raw_response_artifact_cid: string;
      }}>('usage.json');
      const receipt = await read('usage-receipt.json');
      assert.equal(saved.attemptCid, settlement.attemptCid);
      assert.equal(saved.captureBundleCid, evidence.model_capture_bundle.cid);
      assert.equal(saved.usage.model_call_slot_cid, settlement.slotCid);
      assert.deepEqual([saved.usage.input_tokens, saved.usage.output_tokens, saved.usage.observation_origin], [2, 3, 'reported']);
      assert.equal(saved.usage.model_task_contract_cid, taskCid);
      assert.deepEqual(receipt, {subject: subject(), target: 'inferred',
        manifest: {kind: 'usage', status: 'complete', subject: subject(), target: 'inferred',
          items: [{modelCallSlotCid: settlement.slotCid, attemptCid: settlement.attemptCid, status: 'complete'}]}});
      const raw = await readRawHolding(saved.usage.raw_response_artifact_cid);
      usageEvidence = {usage: saved.usage, receipt, raw};
    }
    if (approve && leaseExpired) {
      assert.deepEqual(readClaim(journal, reference!.runDefinitionCid), claimAtParkedCommit);
      assert.equal(journal.prepare(`SELECT 1 FROM actql_records
        WHERE namespace = 'client_model_resource_cut' AND length(record_key) = 143 LIMIT 1`).get(), undefined);
    }
    if (approve && lostCut !== undefined) {
      const row = journal.prepare(`SELECT revision, body FROM actql_records
        WHERE namespace = 'client_model_resource_cut' AND length(record_key) = 143`).get();
      assert(row?.body instanceof Uint8Array);
      const cut = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.deepEqual({revision: row.revision, phase: cut.phase, operationId: cut.operation_id}, lostCutCommit);
    }
  } finally { journal.close(); }
  if (phase === 'cold' && caseId === 'registered-checkpoint') {
    const checkpoint = await read<RunCheckpoint>(checkpointFile);
    const reviewCid = adopted ? checkpoint.checkpointCid : undefined;
    const saved = observeModelOriginals(reference!, reviewCid);
    assert(saved.keys.length > 0);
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
            while (observeModelOriginals(reference!, reviewCid).keys.length !== 0 && realNow() < timeout) await pause(20);
            assert.deepEqual(observeModelOriginals(reference!, reviewCid), {...saved, keys: []}, JSON.stringify(events));
            for (const path of paths) await assert.rejects(access(path), {code: 'ENOENT'});
            if (adopted) reviewRetired = true;
          }
        } finally {await reopened.close();}
      }
    } finally {globalThis.Date = RealDate;}
    assert.equal(observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0, true);
  }
  assert.deepEqual([tlsAttempts, peerConnections, posts], positiveSend ? [1, 1, 1] : [0, 0, 0]);
  assert.equal(credentialReads, approve && !changedRoute && !providerUnavailable && !missingBinding ? 1 : 0);
  if (providerUnavailable) {
    originalInputFingerprint = fingerprintFixtureCombinedModelInput(reference!);
    if (approve) assert.equal(originalInputFingerprint, intactOnReopen);
  }
  assert.deepEqual(Object.values(usageCounts), positiveSend && !adopted ? [1, 1, 1] : [0, 0, 0]);
  if (missingBindingEvidence !== undefined) {
    verifyFixtureCombinedModelInputStillAbsent(reference!, missingBindingEvidence);
  }
  console.log(JSON.stringify({caseId, phase, reference, pid: process.pid,
    adapter, lock, sdk, firstClose, scopedStateFd0, taskCid, terminalCause, approval,
    attempts, settlement, typedResult, usageCounts, usageEvidence, registeredEvidence, credentialReads, tlsAttempts, peerConnections, posts,
    ...(adopted ? {enteredBeforeSend: resourceCutBeforeSend, checkpointIdentity, reviewRetired} : {resourceCutBeforeSend}),
    legacyDatabaseOpens: 0, lostCutCommit, missingOriginalExit, expiryReference, invalidSignatureReason, originalInputFingerprint,
    ...(providerUnavailable ? {activeSelector, unavailableProviderTerminal} : {}),
    ...(reportedJournal === undefined ? {} : {journal: reportedJournal}),
    ...(missingBindingEvidence === undefined ? {} : {missingBindingEvidence})}));
} finally {
  delete process.env.OPENAI_API_KEY;
  process.env = originalEnv;
  tls.connect = originalConnect;
  databasePrototype.exec = realExec;
  stopObservingOpens();
  if (peer) {
    peer.closeAllConnections();
    await new Promise(resolve => peer!.close(resolve));
  }
}
