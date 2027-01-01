// Public same-Run acceptance through the real installed Model/Core driver,
// signed Checkpoint API, SQLite journal and encrypted publication Store.
// Every phase runs in a fresh process. Expected sends and rows are authored
// here, independently of the product's journal/settlement implementation.
import assert from 'node:assert/strict';
import {spawnSync, execFileSync} from 'node:child_process';
import {createDecipheriv, createHash, randomUUID} from 'node:crypto';
import {existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync} from 'node:fs';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as pause} from 'node:timers/promises';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test, {describe} from 'node:test';
import {readOriginalModelCalls, readRunSourceCustody} from '../../scripts/fixtures/committed-model-settlement.fixture.mjs';
const packedInputs = process.env.ACTQL_MODEL_ACCEPTANCE_INPUTS;
const acceptance = packedInputs === undefined ? {
  runtime: {
    client: new URL('../../packages/node/index.mjs', import.meta.url).href,
    httpHost: new URL('../../packages/local-node/http-host.mjs', import.meta.url).href,
    inferFixture: new URL('../../scripts/fixtures/installed-infer-fixture.mjs', import.meta.url).href,
    providerFixture: new URL('../../scripts/fixtures/model-provider-binding-fixture.mjs', import.meta.url).href,
    environment: fileURLToPath(new URL('../../spec/local-check-environment.json', import.meta.url)),
    sourceObserver: new URL('../../scripts/fixtures/two-source-public-query.mjs', import.meta.url).href,
    journalObserver: new URL('../../scripts/fixtures/packed-query-journal.mjs', import.meta.url).href,
    sourceEnvironment: fileURLToPath(new URL('./fixtures/query-amount-environment.json', import.meta.url)),
    duckdbPackage: new URL('../connectors/duckdb/node/package.json', import.meta.url).href,
  },
} : JSON.parse(readFileSync(packedInputs, 'utf8'));
if (packedInputs === undefined) {
  // Prepare only the source installation. Packed acceptance has its own fresh
  // npm installation and must never repair it with checkout dependency links.
  const {prepareSourceNodeClient} = await import('./fixtures/source-node-client.mjs');
  await prepareSourceNodeClient({assemble: true});
}

const processFixture = fileURLToPath(new URL('../../scripts/fixtures/model-resume-public-process.mjs', import.meta.url));
const crashedResumeLeaseMs = 1000;
const expectedRows = (count = 1, acquired = false) => [
  {id: acquired ? 1 : '1', outcome: 'ok', value: {reason: null, risk: 'high'}},
  {id: acquired ? 2 : '2', outcome: 'ok', value: {reason: null, risk: 'low'}},
  {id: acquired ? 3 : '3', outcome: 'ok', value: {reason: null, risk: 'medium'}},
].slice(0, count);

async function fixture(t, settings = {}) {
  const options = settings.transport === 'https' ? settings : {...settings, adopted: true};
  // Bind the fixture to the actual directory before authoring its Source
  // profile. macOS /var and /private/var aliases must not confuse observation.
  const scratch = await realpath(acceptance.scratch ?? tmpdir());
  const root = await mkdtemp(join(scratch, 'actql-public-model-resume-'));
  if (acceptance.preserveArtifacts === true || process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') t.diagnostic(`Model recovery artifacts: ${root}`);
  else t.after(() => rm(root, {recursive: true, force: true}));
  execFileSync('openssl', [
    'req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'host.key',
    '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1',
  ], {cwd: root, stdio: 'ignore'});
  const read = name => JSON.parse(readFileSync(join(root, name), 'utf8'));
  const lines = name => existsSync(join(root, name))
    ? readFileSync(join(root, name), 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse) : [];
  return {root, read, lines,
    phase(phase, changes = {}, expectedExit = 0, expectedCode) {
      const env = {...process.env};
      for (const name of ['ACTQL_LOCAL_STATE_DIR', 'ACTQL_LOCAL_SOURCE_PROFILE',
        'ACTQL_LOCAL_EFFECT_PROFILE']) delete env[name];
      if (packedInputs === undefined) env.ACTQL_TEST_INFER_SOURCE_ADOPTER =
        fileURLToPath(new URL('../../scripts/fixtures/native-source-infer-adoption.mjs', import.meta.url));
      const result = spawnSync(process.execPath, [processFixture], {
        input: JSON.stringify({...options, runtime: acceptance.runtime, root, phase, ...changes}),
        encoding: 'utf8', timeout: 45_000, maxBuffer: 4 * 1024 * 1024,
        env,
      });
      const reportPath = join(root, `${phase}-result.json`);
      const report = existsSync(reportPath) ? read(`${phase}-result.json`) : undefined;
      assert.equal(result.error, undefined, `Process error: ${result.error}`);
      assert.equal(result.status, expectedExit,
        `${phase}: ${JSON.stringify(report)}\n${result.stderr}\n${result.stdout}`);
      assert.ok(report, `Missing independent process report: ${phase}`);
      if (expectedCode === undefined) assert.equal(report.error, undefined, JSON.stringify(report));
      else assert.equal(report.error?.code, expectedCode, JSON.stringify(report));
      if ((options.combined || options.immediate) && expectedExit === 77 && report.ref === undefined) {
        // The physical call can commit before start() returns its public handle.
        return {...report, ref: committedModelReference(root, read('submission-ref.json'))};
      }
      return options.secondModelScope || options.acquired ? {...report, pid: result.pid} : report;
    },
  };
}
const assertSameRun = (first, second) => {
  assert.deepEqual(second.ref, first.ref);
  if (second.runId !== undefined) assert.equal(second.runId, first.runId);
};
const assertInputReleased = report => {
  const work = report.observations.filter(({name}) =>
    name === 'physical_start_reserved' || name === 'dispatch_cleanup_completed');
  assert.deepEqual(work.map(({name}) => name), ['physical_start_reserved', 'dispatch_cleanup_completed']);
  for (const {detail} of work) assert.deepEqual(detail.ref, report.ref);
  const {resourceUsage} = work[1].detail;
  for (const field of ['holdings', 'heldBytes', 'liveReservations', 'liveDelegations',
    'reservedRetentionBytes', 'reservedExecutionBytes', 'reservedTransferBytes', 'reservedAttempts']) {
    assert.equal(resourceUsage[field], '0', field);
  }
};
const assertSends = (f, expected) => {
  assert.deepEqual(f.lines('provider-calls.jsonl').map(value => value.text), expected);
};

test('public Model HTTPS keeps a waiting Model Checkpoint private from an adopted metadata peer', async t => {
  const f = await fixture(t, {transport: 'https', modelMetadataPeer: true});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.summary.kind, 'model_invocation');
  assertSends(f, []);
});

test('public Source and Model https: an adopted metadata peer cannot look up a foreign submission', async t => {
  const f = await fixture(t, {transport: 'https', acquired: true, observeSourceModelBoundary: true, modelMetadataPeer: true});
  const original = f.phase('wait');
  assert.equal(original.status, 'waiting_checkpoint');
  assert.equal(original.source.sourceReadSessions, 1);
  assertSends(f, []);
  const saved = combinedWaitingClosure(f, original.ref);
  const retainedSource = () => waitingModelSourceCustody(f, original.ref.runDefinitionCid);
  const retained = retainedSource();
  assert.ok(retained.holding && retained.holding.bytes > 0);
  assert.deepEqual({...retained.capacity}, {bytes: retained.holding.bytes, objects: 1});

  const peer = f.phase('probe-waiting', {lookupAsAdoptedMetadata: true, observeRetainedModelReads: true});
  assert.ok(Number.isInteger(original.pid) && Number.isInteger(peer.pid));
  assert.notEqual(peer.pid, original.pid);
  assert.equal(peer.submissionLookupWrites, 0);
  assert.equal(peer.sourceCaptureFilesOpened, 0);
  assert.deepEqual(peer.retainedModelReads, {review: 0, model: 0});
  assert.equal(peer.source.sourceReadSessions, 0);
  assert.deepEqual(combinedWaitingClosure(f, original.ref), saved);
  assert.deepEqual(retainedSource(), retained);
  assertSends(f, []);
});

// The original selection reads the Account once. The reviewer and grant
// continuations each borrow its current bytes again on that same Read.
for (const [withdrawOnAnswerRead, when, replaceAccount] of [
  [1, 'after review', false],
  [3, 'before the Host grant', false],
  [3, 'by a same-length replacement before the Host grant', true],
]) {
  test(`public Model https: rejects a signed approval when the Account is withdrawn ${when}`, async t => {
    const f = await fixture(t, {transport: 'https', accountlessAnswer: 'approved'});
    const waiting = f.phase('wait');
    const retained = combinedWaitingClosure(f, waiting.ref);
    const reopened = f.phase('withdraw-account-after-model-review', {withdrawOnAnswerRead, replaceAccount});
    assertSameRun(waiting, reopened);
    assert.equal(reopened.checkpointCid, waiting.summary.checkpointCid);
    assert.ok(reopened.reviewBytes > 0);
    assert.equal(reopened.status, 'waiting_checkpoint');
    assert.deepEqual(combinedWaitingClosure(f, waiting.ref), retained);
    assertSends(f, []);
  });
}

test('public Model https: a signed rejected answer requires a current Account after reopening', async t => {
  const f = await fixture(t, {transport: 'https', accountlessAnswer: 'rejected'});
  const waiting = f.phase('wait');
  const retained = combinedWaitingClosure(f, waiting.ref);
  const refused = f.phase('refuse-accountless-answer');
  assertSameRun(waiting, refused);
  assert.equal(refused.checkpointCid, waiting.summary.checkpointCid);
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref), retained);
  assertSends(f, []);
  const reopened = f.phase('answer-with-account');
  assertSameRun(waiting, reopened);
  assert.equal(reopened.checkpointCid, waiting.summary.checkpointCid);
  assert.ok(reopened.reviewBytes > 0);
  assert.deepEqual(reopened.resolution.results.map(({checkpointCid, status, decision}) =>
    ({checkpointCid, status, decision})), [
    {checkpointCid: waiting.summary.checkpointCid, status: 'committed', decision: 'rejected'},
  ]);
  const replay = f.phase('resume');
  assertSameRun(waiting, replay);
  assert.equal(replay.status, 'cancelled');
  assertSends(f, []);
});

test('public Model HTTPS rejects foreign signatures and original bindings without admitting a provider call', async t => {
  const f = await fixture(t, {transport: 'https'});
  const waiting = f.phase('wait');
  const before = combinedWaitingClosure(f, waiting.ref);
  const refused = f.phase('foreign-model-answers');
  assert.deepEqual(refused.ref, waiting.ref);
  assert.equal(refused.before, 'waiting_checkpoint');
  assert.equal(refused.after, 'waiting_checkpoint');
  assert.deepEqual(refused.attempts, [
    ['Resolution', 'ResolutionAuthenticationFailed'],
    ['compatibility approval', 'ResolutionAuthenticationFailed'],
    ['reviewProjectionCid', 'InvalidResolution'],
    ['preparedInvocationCid', 'InvalidResolution'],
  ].map(([label, reason]) => ({label, results: [{
    checkpointCid: waiting.summary.checkpointCid, status: 'invalid', reason,
  }]})));
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref), before);
  assertSends(f, []);
  const approved = f.phase('approve');
  assertSameRun(waiting, approved);
  assert.equal(approved.status, 'succeeded');
  assert.deepEqual(approved.rows, expectedRows());
  assertSends(f, ['alpha']);
});

test('public Model HTTPS pages original Checkpoints and answers each item independently', async t => {
  const f = await fixture(t, {transport: 'https'});
  const batch = f.phase('batch-model-answers', {resumeAfterAnswer: false});
  assert.deepEqual(batch.first.map(result => result.status), ['committed', 'invalid', 'committed']);
  assert.equal(batch.first[1].reason, 'ResolutionCheckpointMismatch');
  assert.deepEqual(batch.second.map(result => result.status), ['duplicate', 'conflicting', 'committed']);
  if (batch.reconciliation !== undefined) t.diagnostic(JSON.stringify(batch.reconciliation));
  assert.deepEqual(batch.statuses, ['resuming', 'resuming', 'cancelled']);
  assert.deepEqual(batch.approvedTerminal, [
    {status: 'succeeded', physicalStop: 'confirmed'},
    {status: 'succeeded', physicalStop: 'confirmed'},
  ]);
  // Both original Work owners have settled, and the rejected Run never starts.
  const path = join(f.root, 'host/state/client.sqlite3');
  const db = new DatabaseSync(path, {readOnly: true});
  try {
    const sends = f.lines('provider-calls.jsonl').map(call => call.text);
    const inputs = ['alpha', 'bravo', 'charlie'];
    assert.ok(sends.every(text => inputs.includes(text)));
    assert.equal(new Set(batch.references.map(ref => ref.runDefinitionCid)).size, 3);
    const checkpoint = db.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.checkpoint') AS saved
      FROM actql_records WHERE namespace='client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid')=?`);
    const entries = db.prepare(`SELECT record_key FROM actql_records WHERE namespace='client_model_call_originals'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid')=?`);
    for (const [index, {runDefinitionCid}] of batch.references.entries()) {
      const saved = JSON.parse(checkpoint.get(runDefinitionCid).saved);
      const attempts = entries.all(runDefinitionCid);
      const sent = sends.filter(text => text === inputs[index]).length;
      if (index === 2) {
        assert.equal(saved.resolution_cid, batch.second[2].resolutionCid);
        assert.equal(saved.resume_intent, null);
        assert.equal(attempts.length, 0);
        assert.equal(sent, 0);
        continue;
      }
      assert.equal(saved.resolution_cid, batch.first[index * 2].resolutionCid);
      const claim = JSON.parse(saved.resume_intent);
      assert.ok(['claimed', 'completed'].includes(claim.state));
      assert.equal(claim.generation, '1');
      assert.equal(attempts.length, 1);
      assert.equal(sent, 1);
      const [slot] = readOriginalModelCalls(path, runDefinitionCid, 1).calls;
      assert.equal(slot.attemptCid, attempts[0].record_key);
      assert.equal(slot.kind, 'saved');
    }
  } finally {db.close();}
  t.diagnostic(JSON.stringify({batchTimeline: batch.batchTimeline}));
});

test('public Model HTTPS preserves independent batch answers across a committed claim', async t => {
  const f = await fixture(t, {transport: 'https'});
  const first = f.phase('batch-model-claim-cut', {}, 77);
  assert.equal(first.boundary, 'model-batch-original-claim-committed');
  assert.deepEqual(first.detail.statuses, ['resuming', 'resuming', 'waiting_checkpoint']);
  assertSends(f, []);
  const cold = f.phase('batch-model-replay');
  assert.equal(cold.invalid.status, 'invalid');
  assert.equal(cold.invalid.reason, 'ResolutionCheckpointMismatch');
  assert.deepEqual(cold.second.map(result => result.status), ['duplicate', 'conflicting', 'committed']);
  assert.deepEqual(cold.statuses, ['resuming', 'resuming', 'cancelled']);
  assertSends(f, []);
});

function modelJournalSnapshot(journal) {
  const read = new DatabaseSync(journal, {readOnly: true});
  try {
    const records = read.prepare(`SELECT namespace, record_key, revision, hex(body) AS body
      FROM actql_records WHERE namespace IN ('client_runs', 'client_submitted_intents',
        'client_run_reference_index', 'client_checkpoint_id_index', 'client_model_call_ordinals',
        'client_model_call_originals', 'client_model_call_settlements', 'model_evidence_custody',
        'effect_review_custody', 'committed_result') ORDER BY namespace, record_key`).all();
    const reservations = read.prepare(`SELECT * FROM actql_capacity ORDER BY namespace, reservation_key`).all();
    const usage = read.prepare(`SELECT * FROM actql_capacity_usage ORDER BY namespace`).all();
    return createHash('sha256').update(JSON.stringify({records, reservations, usage})).digest('hex');
  } finally {read.close();}
}

function readCombinedModelRun(f) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const {body} = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
    return JSON.parse(Buffer.from(body));
  } finally {database.close();}
}

function directModelCancellationCustody(f) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const run = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
    assert.ok(run);
    const rows = database.prepare(`SELECT namespace, record_key, revision, hex(body) AS body
      FROM actql_records WHERE namespace IN ('client_cancellations', 'client_model_call_originals',
        'client_model_call_settlements') ORDER BY namespace, record_key`).all();
    return {rows, head: JSON.parse(Buffer.from(run.body)).cancellation_head};
  } finally { database.close(); }
}

function combinedWaitingClosure(f, ref) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const runs = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(runs.length, 1);
    const run = JSON.parse(Buffer.from(runs[0].body).toString('utf8'));
    const checkpoint = JSON.parse(run.checkpoint);
    const count = name => database.prepare('SELECT count(*) AS rows FROM actql_records WHERE namespace = ?').get(name).rows;
    return {status: JSON.parse(checkpoint.state).status, updatedAt: checkpoint.updated_at,
      resolutionCid: checkpoint.resolution_cid, resumeIntent: checkpoint.resume_intent,
      cancelHead: run.cancellation_head, cancellations: count('client_cancellations'),
      acceptedCancellations: database.prepare("SELECT count(*) AS rows FROM actql_records WHERE namespace = 'client_cancellations' AND json_extract(CAST(body AS TEXT), '$.action') = 'accepted'").get().rows,
      pending: count('client_pending_checkpoints/' + ref.authorityScopeCid), entries: count('client_model_call_ordinals')};
  } finally {database.close();}
}

function waitingModelSourceCustody(f, runDefinitionCid) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const custody = readRunSourceCustody(database, runDefinitionCid);
    assert.equal(custody.length, 1);
    const [{holding, capacity}] = custody;
    return {holding, capacity};
  } finally {database.close();}
}

function waitingModelReviewCustody(f, checkpointCid) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const ciphertext = database.prepare(`SELECT length(body) AS bytes FROM actql_records
      WHERE namespace = 'effect_review_custody' AND record_key = ?`).get(checkpointCid);
    const capacity = database.prepare(`SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity
      WHERE namespace = 'publication_payload' AND reservation_key = ?`).get('effect-review:' + checkpointCid);
    const marker = database.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
      WHERE namespace = 'expired_checkpoint_review' AND record_key = ?`).get(checkpointCid);
    return {ciphertext, capacity, marker};
  } finally {database.close();}
}

function openCombinedModelEvidence(body, key, role, cid) {
  const envelope = JSON.parse(Buffer.from(body));
  assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
  const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
  decipher.setAAD(Buffer.from(`${envelope.version}\0${role}\0${cid}`));
  decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
  return Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
}

function modelEvidenceKeyPath(f) {
  return join(f.root, 'host', 'state', 'private-evidence.key');
}

function readCombinedModelSettlement(f, ordinal, attemptCid, roles) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const row = attemptCid === undefined
      ? database.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_model_call_settlements'
          AND json_extract(CAST(body AS TEXT), '$.slot') = ?`).get(ordinal)
      : database.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_model_call_settlements'
          AND record_key = ?`).get(attemptCid);
    assert.ok(row, 'the saved call has a settlement');
    const settlement = JSON.parse(Buffer.from(row.body));
    assert.equal(settlement.slot, ordinal);
    const evidence = new Map(settlement.evidence.map(leaf => [leaf.role, leaf]));
    assert.equal(evidence.size, settlement.evidence.length);
    const state = evidence.has('model_invocation_evidence') ? 'SavedSuccess' : 'SavedFailure';
    const holdings = roles.map(role => {
      const leaf = evidence.get(role);
      assert.ok(leaf, role);
      assert.match(leaf.cid, /^sha256:[0-9a-f]{64}$/u);
      assert.match(leaf.holding_cid, /^sha256:[0-9a-f]{64}$/u);
      const stored = database.prepare(`SELECT revision, body FROM actql_records
        WHERE namespace = 'model_evidence_custody' AND record_key = ?`).get(leaf.holding_cid);
      assert.equal(stored?.revision, 0, role);
      assert.ok(stored.body instanceof Uint8Array && stored.body.length > 0);
      return {role, cid: leaf.cid, holding: leaf.holding_cid, recordCid: createHash('sha256').update(stored.body).digest('hex')};
    });
    return {state, holdings};
  } finally {database.close();}
}

function combinedModelEvidence(f, ordinal, role) {
  return readCombinedModelSettlement(f, ordinal, undefined, [role]).holdings[0];
}

function assertSavedModelFailure(f, ordinal = 0) {
  const saved = readCombinedModelSettlement(f, ordinal, undefined,
    ['model_raw_response', 'model_slot_capture', 'model_attempt_outcome']);
  assert.equal(saved.state, 'SavedFailure');
}

function combinedModelCalls(f, count, withoutCapturedInput = false) {
  const path = join(f.root, 'host', 'state', 'client.sqlite3');
  const {run_definition_cid} = JSON.parse(readCombinedModelRun(f).run_definition);
  // A bare Run CID indexes the initial call scope, not an entered slot.
  const {calls} = readOriginalModelCalls(path, run_definition_cid, count, withoutCapturedInput);
  return calls.map((call, ordinal) => {
    if (call.kind === 'unsent') return 'Unsent';
    if (call.kind === 'unknown') return 'EnteredUnknown';
    return readCombinedModelSettlement(f, ordinal, call.attemptCid, ['model_slot_capture']).state;
  });
}

function savedCombinedModelContinuation(f, ref) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  const key = readFileSync(modelEvidenceKeyPath(f));
  try {
    const runs = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(runs.length, 1);
    const run = JSON.parse(Buffer.from(runs[0].body));
    assert.equal(JSON.parse(run.run_definition).run_definition_cid, ref.runDefinitionCid);
    const {checkpoint_cid, continuation_state_cid} = JSON.parse(JSON.parse(run.checkpoint).checkpoint);
    const scopeBody = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_model_call_scopes' AND record_key = ?")
      .get(ref.runDefinitionCid)?.body;
    assert.ok(scopeBody, 'the Run names its original Model scope');
    const scope = Buffer.from(scopeBody).toString('utf8');
    assert.equal(scope.length, 142, 'one Model scope and its input CID');
    assert.match(scope.slice(0, 71), /^sha256:[0-9a-f]{64}$/u);
    assert.match(scope.slice(71), /^sha256:[0-9a-f]{64}$/u);
    const stored = database.prepare("SELECT body FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?")
      .get(checkpoint_cid + '/continuation')?.body;
    assert.ok(stored, 'the Checkpoint names its encrypted continuation');
    const bytes = openCombinedModelEvidence(stored, key, 'continuation_record', continuation_state_cid);
    try {
      assert.equal(`sha256:${createHash('sha256').update(bytes).digest('hex')}`, continuation_state_cid);
      const record = JSON.parse(bytes);
      assert.equal(record.version, 'actql-installed-model-checkpoint-storage/0.1');
      assert.equal(record.run_definition_cid, ref.runDefinitionCid);
      assert.equal(record.model_invocation_scope_cid, scope.slice(0, 71));
      const wire = record.continuation_wire;
      return {scope, wire, body: JSON.parse(wire)};
    } finally {bytes.fill(0);}
  } finally {key.fill(0); database.close();}
}

function savedModelOriginalRows(f) {
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_runs', 'client_model_call_scopes', 'model_evidence_custody', 'client_model_call_ordinals')
      ORDER BY namespace, record_key`).all();
  } finally {database.close();}
}

test('public Model https: refuses a replaced Checkpoint key before opening saved Model data', async t => {
  const f = await fixture(t, {transport: 'https'});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  const saved = savedModelOriginalRows(f);
  assert.ok(saved.some(row => row.namespace === 'model_evidence_custody'));
  const key = modelEvidenceKeyPath(f);
  const binding = join(f.root, 'host', 'state', 'private-evidence-binding');
  const originalBinding = readFileSync(binding);
  renameSync(key, `${key}.original`);
  try {
    writeFileSync(key, Buffer.alloc(32, 7), {flag: 'wx', mode: 0o600});
    const refusal = f.phase('approve-mismatched-key', {observeRetainedModelReads: true},
      1, 'LocalHostOpeningUnavailable');
    assert.deepEqual(refusal.ref, waiting.ref);
    assert.deepEqual(refusal.retainedModelReads, {review: 0, model: 0});
    assert.deepEqual(readFileSync(binding), originalBinding);
    assert.deepEqual(savedModelOriginalRows(f), saved);
    assertSends(f, []);
  } finally {renameSync(`${key}.original`, key);}
  const cold = f.phase('wait', {attachOriginal: true, observeRetainedModelReads: true});
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'waiting_checkpoint');
  assert.deepEqual(cold.summary, waiting.summary);
  assert.deepEqual(cold.review, waiting.review);
  assert.ok(cold.retainedModelReads.review > 0);
  assert.ok(cold.retainedModelReads.model > 0);
  assert.deepEqual(savedModelOriginalRows(f), saved);
  assertSends(f, []);

  const approved = f.phase('approve');
  assertSameRun(waiting, approved);
  assert.equal(approved.status, 'succeeded');
  assert.deepEqual(approved.rows, expectedRows());
  assertSends(f, ['alpha']);
  const replay = f.phase('resume', {attachOriginal: true});
  assertSameRun(waiting, replay);
  assert.equal(replay.status, 'succeeded');
  assert.deepEqual(replay.rows, approved.rows);
  assertSends(f, ['alpha']);
});

test('public Model https: refuses a saved request from another Run before opening Model data', async t => {
  const f = await fixture(t, {transport: 'https', resumeAfterAnswer: false});
  const {runs: [selected, sibling]} = f.phase('cold-batch-wait');
  const path = join(f.root, 'host', 'state', 'client.sqlite3');
  const database = new DatabaseSync(path);
  const rowFor = database.prepare(`SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`);
  const first = rowFor.get(selected.ref.runDefinitionCid);
  const other = rowFor.get(sibling.ref.runDefinitionCid);
  const scope = database.prepare(`SELECT body FROM actql_records
    WHERE namespace = 'client_model_call_scopes' AND record_key = ?`).get(selected.ref.runDefinitionCid);
  database.close();
  const firstRun = JSON.parse(Buffer.from(first.body));
  const otherRun = JSON.parse(Buffer.from(other.body));
  assert.equal(selected.ref.authorityScopeCid, sibling.ref.authorityScopeCid);
  assert.notEqual(firstRun.request, otherRun.request);
  const inputCid = Buffer.from(scope.body).toString('utf8', 71);
  const modelFile = join(f.root, 'host', 'results', '.model-evidence',
    `input-${selected.ref.runDefinitionCid.slice(7)}-${inputCid.slice(7)}`);
  const encrypted = readFileSync(modelFile);
  const writeRequest = body => {
    const journal = new DatabaseSync(path);
    try {
      assert.equal(journal.prepare(`UPDATE actql_records SET body = ?
        WHERE namespace = 'client_runs' AND record_key = ?`).run(body, first.record_key).changes, 1);
    } finally {journal.close();}
  };
  writeRequest(Buffer.from(JSON.stringify({...firstRun, request: otherRun.request})));
  const saved = savedModelOriginalRows(f);
  try {
    const refused = f.phase('probe-changed-request');
    assert.equal(refused.code, 'RunStateAccessDenied');
    assert.equal(refused.selectedRun, undefined);
    assert.equal(refused.calls, 0);
    assert.deepEqual(refused.modelEvidenceOpenNames.filter(name => name !== 'pending'), []);
    assert.deepEqual(readFileSync(modelFile), encrypted);
    assert.deepEqual(savedModelOriginalRows(f), saved);
    assertSends(f, []);
  } finally {writeRequest(first.body);}
  const restored = f.phase('probe-changed-request');
  assert.deepEqual(restored.selectedRun, selected);
  assert.equal(restored.code, 'waiting_checkpoint');
  assertSends(f, []);
});

function committedModelReference(root, submission) {
  const db = new DatabaseSync(join(root, 'host/state/client.sqlite3'), {readOnly: true});
  try {
    const rows = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'").all();
    assert.equal(rows.length, 1);
    const original = JSON.parse(Buffer.from(rows[0].body));
    assert.deepEqual(JSON.parse(original.reference), submission);
    const admitted = JSON.parse(original.run_admission);
    const run = readCombinedModelRun({root});
    assert.equal(run.request, admitted.request);
    const definition = JSON.parse(run.run_definition);
    assert.equal(definition.run_definition_cid, admitted.run_definition_cid);
    const authorityScopeCid = JSON.parse(run.request).authority_scope_cid;
    assert.equal(authorityScopeCid, submission.epoch.authorityScopeCid);
    return {namespaceId: definition.scope_id, authorityScopeCid, runDefinitionCid: admitted.run_definition_cid};
  } finally { db.close(); }
}

function savedSettlementHoldings(f, detail) {
  const database = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
  try {
    const row = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_model_call_settlements' AND record_key = ?")
      .get(detail.attemptCid);
    const settlement = JSON.parse(Buffer.from(row.body));
    assert.equal(settlement.run_definition_cid, detail.runDefinitionCid);
    assert.equal(settlement.attempt_cid, detail.attemptCid);
    assert.equal(settlement.slot, 0);
    const read = database.prepare("SELECT body FROM actql_records WHERE namespace = 'model_evidence_custody' AND record_key = ?");
    assert.deepEqual(settlement.evidence.map(item => item.role).sort(), [
      'model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_capture_bundle',
      'model_dispatch_authority', 'model_invocation_evidence', 'model_slot_capture',
    ]);
    assert.equal(new Set(settlement.evidence.map(item => item.holding_cid)).size, settlement.evidence.length);
    return settlement.evidence.map(item => {
      const held = read.get(item.holding_cid);
      assert.ok(held?.body.length, item.role);
      return {...item, digest: createHash('sha256').update(held.body).digest('hex')};
    });
  } finally {database.close();}
}

test('public Model: combined direct Allow publishes from saved responses after restart', async t => {
  const f = await fixture(t, {immediate: true, combined: true, count: 3});
  const saved = f.phase('immediate-crash-saved', {}, 77);
  assert.equal(saved.boundary, 'infer_model_settlement_committed');
  assertSends(f, ['alpha']);
  const pendingEvidence = join(f.root, 'host/results/.model-evidence/pending');
  const holdings = savedSettlementHoldings(f, saved.detail);
  const resumed = f.phase('resume');
  assert.deepEqual(resumed.ref, saved.ref);
  assert.equal(resumed.status, 'succeeded');
  assert.deepEqual(readdirSync(pendingEvidence), []);
  assert.deepEqual(savedSettlementHoldings(f, saved.detail), holdings);
  assert.deepEqual(resumed.rows, expectedRows(3));
  assertSends(f, ['alpha', 'bravo', 'charlie']);
  const replay = f.phase('resume-again');
  assert.deepEqual(savedSettlementHoldings(f, saved.detail), holdings);
  assertSameRun(resumed, replay);
  assert.deepEqual(replay.rows, resumed.rows);
  assertSends(f, ['alpha', 'bravo', 'charlie']);
});

for (const invalid of ['overcount', 'missing Entry', 'orphan settlement']) {
  test(`public Model: combined direct recovery refuses ${invalid} before sending`, async t => {
    const f = await fixture(t, {immediate: true, combined: true, count: 3});
    const lost = f.phase('immediate-crash-unknown', {}, 77);
    assertSends(f, ['alpha', 'bravo']);
    const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'));
    try {
      if (invalid === 'overcount') {
        for (const table of ['actql_capacity', 'actql_capacity_usage']) {
          const updated = db.prepare(`UPDATE ${table} SET reserved_objects = reserved_objects + 1
            WHERE namespace = 'client_model_call_originals'`).run();
          assert.equal(updated.changes, 1);
        }
      } else {
        const removed = db.prepare(`DELETE FROM actql_records WHERE namespace = 'client_model_call_originals'
          AND (record_key IN (SELECT record_key FROM actql_records
            WHERE namespace = 'client_model_call_settlements')) = ?`).run(Number(invalid === 'orphan settlement'));
        assert.equal(removed.changes, 1);
      }
    } finally { db.close(); }
    if (invalid === 'overcount') {
      const resumed = f.phase('resume');
      assert.deepEqual(resumed.ref, lost.ref);
      assert.equal(resumed.status, 'needs_reconciliation');
    } else {
      const originals = () => {
        const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
        try {
          return db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
            WHERE namespace IN ('client_model_call_originals', 'client_model_call_ordinals',
              'client_model_call_settlements', 'model_evidence_custody')
            ORDER BY namespace, record_key`).all();
        } finally {db.close();}
      };
      const damaged = originals();
      const refused = f.phase('resume', {}, 1, 'SubmissionUnknown');
      assert.equal(refused.error.cause, 'ClientHostFailure');
      const observed = f.phase('probe-damaged-direct-model');
      assert.deepEqual(observed.submissionRef, f.read('submission-ref.json'));
      assert.deepEqual(observed.admittedRef, lost.ref);
      assert.equal(JSON.parse(readCombinedModelRun(f).run_definition).run_definition_cid, lost.ref.runDefinitionCid);
      const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
      try {
        assert.equal(db.prepare("SELECT count(*) AS total FROM actql_records WHERE namespace = 'committed_result'").get().total, 0);
      } finally {db.close();}
      assert.deepEqual(originals(), damaged);
    }
    assertSends(f, ['alpha', 'bravo']);
  });
}

test('public Model: combined direct recovery crosses a page of published Run keys', async t => {
  const f = await fixture(t, {immediate: true, combined: true, count: 3});
  const lost = f.phase('immediate-crash-saved', {}, 77);
  assert.equal(lost.boundary, 'infer_model_settlement_committed');
  assertSends(f, ['alpha']);
  const prefix = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
    lost.ref.runDefinitionCid, 3).calls[0];
  const saved = prefix();
  assert.equal(saved.kind, 'saved');
  const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'));
  try {
    const insert = db.prepare('INSERT INTO actql_records (namespace, record_key, revision, body) VALUES (?, ?, 0, ?)');
    for (let index = 0; index < 16; index++) {
      const definition = `sha256:${index.toString(16).padStart(64, '0')}`;
      assert.ok(definition < lost.ref.runDefinitionCid);
      const wire = JSON.stringify({authority_scope_cid: lost.ref.authorityScopeCid,
        namespace_id: lost.ref.namespaceId, run_definition_cid: definition, version: 'actql-public-index-key/0.1'});
      const publicKey = createHash('sha256').update(wire).digest('hex');
      // These entries exercise discovery. Their bodies cannot be read as Runs.
      insert.run('client_model_call_scopes', definition, Buffer.from('scope index must stay unopened'));
      insert.run('public_index', publicKey, Buffer.from('public head must stay unopened'));
    }
  } finally { db.close(); }
  const resumed = f.phase('resume');
  assert.deepEqual(resumed.ref, lost.ref);
  assert.equal(resumed.status, 'succeeded');
  assert.deepEqual(resumed.rows, expectedRows(3));
  assert.deepEqual(prefix(), saved);
  assertSends(f, ['alpha', 'bravo', 'charlie']);
  assert.deepEqual(resumed.observations.filter(value => value.name === 'model_resume_failed'), []);
});

test('public Model: another process cannot recover the same combined direct Run', async t => {
  const f = await fixture(t, {immediate: true, combined: true, count: 3});
  const lost = f.phase('immediate-crash-saved', {}, 77);
  assert.equal(lost.boundary, 'infer_model_settlement_committed');
  assertSends(f, ['alpha']);
  const prefix = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
    lost.ref.runDefinitionCid, 3).calls[0];
  const saved = prefix();
  assert.equal(saved.kind, 'saved');
  const resumed = f.phase('resume-contended');
  assert.deepEqual(resumed.ref, lost.ref);
  assert.equal(resumed.status, 'succeeded');
  assert.deepEqual(resumed.rows, expectedRows(3));
  assert.deepEqual(prefix(), saved);
  assert.equal(f.read('contending-process.json').status, 0);
  const observer = f.read('contending-open-result.json');
  assertSameRun(resumed, observer);
  assert.equal(observer.status, 'running');
  assert.equal(observer.calls, 3);
  assertSends(f, ['alpha', 'bravo', 'charlie']);
  assertSameRun(resumed, f.phase('resume-again'));
  assertSends(f, ['alpha', 'bravo', 'charlie']);
});

for (const count of [1, 2]) {
  const title = 'public Model: combined direct composed Run restores both Model scopes';
  test(count === 1 ? title : title + ' with an untouched suffix', async t => {
    // The four responses alone occupy all 32 default payload objects.
    // Fund the existing per-scope evidence bound for both scopes.
    const f = await fixture(t, {immediate: true, combined: true, composed: true, readComposedOther: true, count,
      ...(count === 1 ? {} : {batches: 1, retainedEvidenceObjects: 2 * (count * 7 + 3)})});
    const lost = f.phase('immediate-crash-saved', {}, 77);
    assert.equal(lost.boundary, 'infer_model_settlement_committed');
    const resumed = f.phase('resume');
    assert.deepEqual(resumed.ref, lost.ref);
    assert.equal(resumed.status, 'succeeded');
    const expected = expectedRows(count);
    const expectedOther = [
      {id: '1', outcome: 'ok', value: {reason: null, risk: 'medium'}},
      {id: '2', outcome: 'ok', value: {reason: null, risk: 'high'}},
    ].slice(0, count);
    assert.deepEqual(resumed.rows, expected);
    assert.deepEqual(resumed.otherRows, expectedOther);
    const inputs = ['alpha', 'bravo'].slice(0, count);
    assertSends(f, [...inputs, ...inputs.map(input => 'second-' + input)]);
    const cold = f.phase('resume-again');
    assertSameRun(resumed, cold);
    assert.equal(cold.status, 'succeeded');
    assert.ok(Number.isSafeInteger(resumed.pid) && Number.isSafeInteger(cold.pid));
    assert.notEqual(cold.pid, resumed.pid);
    assert.deepEqual(cold.rows, expected);
    assert.deepEqual(cold.otherRows, expectedOther);
    assert.equal(f.lines('provider-calls.jsonl').length, 2 * count);
  });
}

test('public Model https: direct composed Run retains a lost first response in the next scope', async t => {
  const f = await fixture(t, {transport: 'https', immediate: true, combined: true, composed: true,
    count: 1, lostResponseInput: 'second-alpha'});
  const lost = f.phase('immediate-crash-unknown', {}, 77);
  assert.equal(lost.boundary, 'provider_response_lost');
  const sent = ['alpha', 'second-alpha'];
  assertSends(f, sent);
  const resumed = f.phase('resume');
  assert.deepEqual(resumed.ref, lost.ref);
  assert.equal(resumed.status, 'needs_reconciliation');
  assert.equal(resumed.rows, undefined);
  assertSends(f, sent);
  const again = f.phase('resume-again', {attachOriginal: true});
  assertSameRun(resumed, again);
  assert.equal(again.status, 'needs_reconciliation');
  assert.equal(again.control.physical_stop, 'unknown');
  assertSends(f, sent);
});

test('public Model https: composed Run restores a complete provider failure before unsent work', async t => {
  for (const onNonSuccess of ['outcomes', 'fail']) {
    const f = await fixture(t, {transport: 'https', immediate: true, combined: true, composed: true,
      count: 1, onNonSuccess, providerError: {input: 'alpha', status: 429}});
    const stopped = f.phase('immediate-crash-saved', {}, 77);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    assertSends(f, ['alpha']);
    assertSavedModelFailure(f);
    const outcomes = onNonSuccess === 'outcomes';
    for (const phase of ['resume', 'resume-again']) {
      const recovered = f.phase(phase);
      assertSameRun(stopped, recovered);
      assert.equal(recovered.status, outcomes ? 'succeeded' : 'failed');
      assert.deepEqual(recovered.rows, outcomes ? [{id: '1', outcome: 'failed:rate_limit', value: null}] : undefined);
      assertSends(f, outcomes ? ['alpha', 'second-alpha'] : ['alpha']);
    }
  }
});

for (const input of ['alpha', 'bravo']) {
  test('public Model https: direct composed Run retains the first scope overrun at ' + input, async t => {
    const f = await fixture(t, {transport: 'https', immediate: true, combined: true, composed: true,
      count: 3, usageOverflowInput: input});
    const stopped = f.phase('immediate-crash-saved', {}, 77);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    const sent = input === 'alpha' ? ['alpha'] : ['alpha', 'bravo'];
    assertSends(f, sent);
    for (const phase of ['resume', 'resume-again']) {
      const recovered = f.phase(phase);
      assertSameRun(stopped, recovered);
      assert.equal(recovered.status, 'failed');
      assert.equal(recovered.rows, undefined);
      assertSends(f, sent);
    }
  });
}

for (const count of [3, 4]) {
  test(`public Model https: a saved overrun preserves the unanswered Entry across restart with ${count} rows`, async t => {
    const inputTexts = ['alpha', 'bravo', 'charlie', 'delta'].slice(0, count);
    const f = await fixture(t, {transport: 'https', immediate: true, combined: true, count, inputTexts,
      onNonSuccess: 'outcomes', usageOverflowInput: 'charlie'});
    const readCalls = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
      JSON.parse(readCombinedModelRun(f).run_definition).run_definition_cid, count).calls;
    const lost = f.phase('immediate-crash-unknown', {}, 77);
    assert.equal(lost.boundary, 'provider_response_lost');
    assertSends(f, ['alpha', 'bravo']);
    const unknown = readCalls()[1];
    assert.equal(unknown.kind, 'unknown');

    const stopped = f.phase('resume-crash-saved', {}, 77);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    assert.equal(stopped.detail.slot, 2);
    const sent = ['alpha', 'bravo', 'charlie'];
    assertSends(f, sent);
    const before = readCalls();
    assert.deepEqual(before[1], unknown);
    assert.deepEqual(combinedModelCalls(f, count),
      ['SavedSuccess', 'EnteredUnknown', 'SavedFailure', 'Unsent'].slice(0, count));
    assertSavedModelFailure(f, 2);

    const journal = join(f.root, 'host/state/client.sqlite3');
    const unchanged = modelJournalSnapshot(journal);
    const observed = f.phase('settled-only-probe');
    assert.equal(observed.runId, stopped.runId);
    assert.equal(modelJournalSnapshot(journal), unchanged);
    assertSends(f, sent);

    const resumed = f.phase('resume');
    assertSameRun(observed, resumed);
    assert.equal(resumed.runId, stopped.runId);
    assert.equal(resumed.ref.runDefinitionCid, stopped.detail.runDefinitionCid);
    assert.equal(resumed.status, 'needs_reconciliation');
    assert.equal(resumed.rows, undefined);
    assertSends(f, sent);
    const again = f.phase('resume-again', {attachOriginal: true});
    assertSameRun(resumed, again);
    assert.equal(again.status, 'needs_reconciliation');
    assert.equal(again.control.physical_stop, 'unknown');
    assert.equal(again.rows, undefined);
    assert.deepEqual(readCalls(), before);
    assertSavedModelFailure(f, 2);
    assertSends(f, sent);
  });
}

for (const onNonSuccess of ['outcomes', 'fail']) {
  const transport = 'https';
  test(`public Model ${transport}: combined direct Allow recovers only unsent work after response loss under ${onNonSuccess}`, async t => {
    const f = await fixture(t, {transport, immediate: true, combined: true, count: 3, onNonSuccess});
    const lost = f.phase('immediate-crash-unknown', {}, 77);
    assert.equal(lost.boundary, 'provider_response_lost');
    assertSends(f, ['alpha', 'bravo']);
    assert.equal(existsSync(join(f.root, 'host/state/client.sqlite3')), true);
    const readEntries = () => {
      const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
      try {
        return db.prepare(`SELECT ordinal.record_key AS slot, entry.record_key AS attempt,
          settlement.record_key IS NOT NULL AS settled FROM actql_records ordinal
          JOIN actql_records entry ON entry.namespace = 'client_model_call_originals'
            AND entry.record_key = CAST(ordinal.body AS TEXT)
          LEFT JOIN actql_records settlement ON settlement.namespace = 'client_model_call_settlements'
            AND settlement.record_key = entry.record_key
          WHERE ordinal.namespace = 'client_model_call_ordinals' ORDER BY ordinal.record_key`).all();
      } finally { db.close(); }
    };
    const before = readEntries();
    assert.deepEqual(before.map(value => value.settled), [1, 0]);
    const resumed = f.phase('resume');
    assert.deepEqual(resumed.ref, lost.ref);
    assert.equal(resumed.status, 'needs_reconciliation');
    assert.equal(resumed.rows, undefined);
    const expected = onNonSuccess === 'outcomes' ? ['alpha', 'bravo', 'charlie'] : ['alpha', 'bravo'];
    assertSends(f, expected);
    const after = readEntries();
    assert.deepEqual(after.slice(0, 2), before);
    assert.deepEqual(after.map(value => value.settled), onNonSuccess === 'outcomes' ? [1, 0, 1] : [1, 0]);
    const replay = f.phase('resume-again');
    assertSameRun(resumed, replay);
    assert.equal(replay.status, 'needs_reconciliation');
    assertSends(f, expected);
    assert.deepEqual(readEntries(), after);
  });
}

for (const transport of ['local', 'https']) {
  test(`public Model ${transport}: immediate Allow finishes once across process restart`, async t => {
    const f = await fixture(t, {transport, immediate: true, adopted: true});
    const finished = f.phase('immediate');
    assert.equal(finished.status, 'succeeded', JSON.stringify(finished));
    assert.equal(finished.checkpoint, null);
    assert.equal(finished.resultAvailable, true);
    assert.deepEqual(finished.rows, expectedRows());
    assertSends(f, ['alpha']);
    const replay = f.phase('resume');
    assertSameRun(finished, replay);
    assert.equal(replay.status, 'succeeded');
    assert.equal(replay.checkpoint, null);
    assert.equal(replay.resultAvailable, true);
    assert.deepEqual(replay.rows, expectedRows());
    assertSends(f, ['alpha']);
  });
}

{
  const transport = 'https';
  for (const [name, inputTexts] of [
    ['Unicode and CR', ['e\u0301', '\u00e9', '\r']],
    ['LF, CRLF and nested strings', ['\n', '\r\n', 'nested e\u0301 \u00e9\r\n\r\n']],
  ]) {
    test(`public Model ${transport}: exact ${name} survives saved input and process restart`, async t => {
      const f = await fixture(t, {transport, count: 3, inputTexts});
      const waiting = f.phase('wait');
      assertSends(f, []);
      const continuation = savedCombinedModelContinuation(f, waiting.ref);
      assert.deepEqual(continuation.body.submission.input.stages[0].steps[0].values.rows,
        inputTexts.map((text, index) => ({id: String(index + 1), text})));
      const waitingAgain = f.phase('wait');
      assertSameRun(waiting, waitingAgain);
      const restoredContinuation = savedCombinedModelContinuation(f, waiting.ref);
      assert.equal(restoredContinuation.scope, continuation.scope);
      assert.equal(restoredContinuation.wire, continuation.wire);
      assert.deepEqual(restoredContinuation.body.submission.input.stages[0].steps[0].values.rows,
        inputTexts.map((text, index) => ({id: String(index + 1), text})));
      assertSends(f, []);
      const approved = f.phase('approve');
      assertSameRun(waiting, approved);
      assert.equal(approved.status, 'succeeded');
      assert.deepEqual(approved.rows, expectedRows(3));
      assertSends(f, inputTexts);
      assert.equal(savedCombinedModelContinuation(f, waiting.ref).scope, continuation.scope);
      assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'SavedSuccess', 'SavedSuccess']);
      const resumed = f.phase('resume-again');
      assertSameRun(waiting, resumed);
      assert.equal(resumed.status, 'succeeded');
      assert.deepEqual(resumed.rows, expectedRows(3));
      assertSends(f, inputTexts);
      assert.equal(savedCombinedModelContinuation(f, waiting.ref).scope, continuation.scope);
    });
  }

  test(`public Model ${transport}: immediate Allow records a sent unknown before provider invocation`, async t => {
    const f = await fixture(t, {transport, immediate: true, count: 3});
    const crash = f.phase('immediate-crash-unknown', {}, 77);
    assert.equal(crash.boundary, 'provider_response_lost');
    assertSends(f, ['alpha', 'bravo']);
    const before = readCombinedModelRun(f);
    assert.equal(before.checkpoint, null);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent'],
      'the physical provider exits before returning, so its entry must already be durable');
    const resumed = f.phase('resume');
    assert.deepEqual(resumed.ref, crash.ref);
    assert.equal(resumed.runId, JSON.parse(before.run_definition).run_id);
    assert.equal(resumed.status, 'needs_reconciliation');
    assert.equal(resumed.rows, undefined);
    assertSends(f, ['alpha', 'bravo', 'charlie']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'SavedSuccess']);
    const again = f.phase('resume-again');
    assertSameRun(resumed, again);
    assert.equal(again.status, 'needs_reconciliation');
    assertSends(f, ['alpha', 'bravo', 'charlie']);
  });

  test(`public Model ${transport}: approval and process restart retain one Run and physical calls 0→1→1`, async t => {
    const f = await fixture(t, {transport, assertModelInputReleased: true});
    const waiting = f.phase('wait');
    assertInputReleased(waiting);
    assert.equal(waiting.status, 'waiting_checkpoint');
    assertSends(f, []);
    const original = savedCombinedModelContinuation(f, waiting.ref);
    assert.equal(waiting.summary.subject.runId, waiting.runId);
    assert.deepEqual(combinedModelCalls(f, 1), ['Unsent']);
    const finished = f.phase('approve');
    assertSameRun(waiting, finished);
    assert.equal(finished.status, 'succeeded', JSON.stringify(finished));
    assert.deepEqual(finished.rows, expectedRows());
    assertSends(f, ['alpha']);
    assert.deepEqual(combinedModelCalls(f, 1), ['SavedSuccess']);
    assert.equal(savedCombinedModelContinuation(f, waiting.ref).scope, original.scope);
    const accounting = combinedModelEvidence(f, 0, 'model_attempt_accounting');
    const replay = f.phase('duplicate');
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'succeeded');
    assert.deepEqual(replay.rows, expectedRows());
    assertSends(f, ['alpha']);
    assert.deepEqual(combinedModelEvidence(f, 0, 'model_attempt_accounting'), accounting);
  });

  test(`public Model ${transport}: deferred approval resumes the same Run on cold start`, async t => {
    await deferredModelApproval(t, false);
    if (transport === 'https') await t.test('with Host observation', t => deferredModelApproval(t, true));
  });

  async function deferredModelApproval(t, observeHost) {
    const checkpointTtlMs = 90_000;
    const f = await fixture(t, {transport, observeHost, resumeAfterAnswer: false,
      modelAuthorizationLimits: {checkpoint_ttl_ms: checkpointTtlMs, max_review_bytes: 128 * 1024}});
    const waiting = f.phase('wait');
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(Date.parse(waiting.summary.expiresAt) - Date.parse(waiting.summary.createdAt), checkpointTtlMs);
    const limited = f.phase('probe-small-review', {reviewRequestBytes: 16});
    assertSameRun(waiting, limited);
    assert.equal(limited.status, 'waiting_checkpoint');
    assertSends(f, []);
    const approved = f.phase('approve-deferred', {}, 77);
    assertSameRun(waiting, approved);
    assert.equal(approved.checkpointCid, waiting.summary.checkpointCid);
    const saved = JSON.parse(readCombinedModelRun(f).checkpoint);
    const [answer] = f.read('model_invocation-signed.json');
    assert.deepEqual(JSON.parse(saved.verified_wire).resolution, JSON.parse(answer.resolutionWire));
    assert.equal(JSON.parse(saved.state).status, 'resuming');
    assert.equal(JSON.parse(saved.resume_intent).state, 'pending');
    assertSends(f, []);
    const recovered = f.phase('reconcile-approved', {attachOriginal: true});
    assertSameRun(waiting, recovered);
    assert.equal(recovered.status, 'succeeded');
    assert.equal(recovered.control.physical_stop, 'confirmed');
    assert.deepEqual(recovered.rows, expectedRows());
    assertSends(f, ['alpha']);
    const replay = f.phase('resume-approved-again');
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'succeeded');
    assert.deepEqual(replay.rows, expectedRows());
    assert.deepEqual(replay.resolution.results.map(result =>
      [result.status, result.checkpointCid, result.resolutionCid]), [
      ['duplicate', waiting.summary.checkpointCid, saved.resolution_cid],
    ]);
    assertSends(f, ['alpha']);
  }

}

test('public Model https: a synchronous provider exception closes once and exposes the same uncertain Run without resending', async t => {
  const f = await fixture(t, {transport: 'https', count: 2, onNonSuccess: 'fail'});
  const waiting = f.phase('wait');
  // A successful phase exits only after its one Host close has finished.
  const interrupted = f.phase('approve', {providerReplyLoss: 'throw'});
  assert.deepEqual(interrupted.ref, waiting.ref);
  assert.equal(interrupted.runId, waiting.runId);
  assert.equal(interrupted.status, 'needs_reconciliation');
  assertSends(f, ['alpha']);
  assert.deepEqual(combinedModelCalls(f, 2), ['EnteredUnknown', 'Unsent']);

  const recovered = f.phase('resume');
  assert.deepEqual(recovered.ref, waiting.ref);
  assert.equal(recovered.runId, waiting.runId);
  assert.equal(recovered.status, 'needs_reconciliation');
  assertSends(f, ['alpha']);
  assert.deepEqual(combinedModelCalls(f, 2), ['EnteredUnknown', 'Unsent']);
});

async function resumeClaimedModel(f, waiting, sent, {cancel = false} = {}) {
  const claim = () => JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent);
  const prefix = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
    waiting.ref.runDefinitionCid, 3).calls.slice(0, sent.length);
  const original = claim();
  const entered = prefix();
  assert.equal(original.state, 'claimed');
  const expires = Number(original.lease_expires_ms);
  assert.ok(Number.isSafeInteger(expires) && Date.now() < expires);
  const attached = cancel ? f.phase('cancel-unknown-during-lease') : f.phase('probe', {attachOriginal: true});
  assertSameRun(waiting, attached);
  assert.equal(attached.status, 'resuming');
  if (cancel) {
    assert.equal(attached.control.cancellation_requested, true);
    assert.equal(attached.observations.some(({name}) => name === 'physical_start_reserved'), false);
    assert.equal(combinedWaitingClosure(f, waiting.ref).acceptedCancellations, 1);
  }
  assert.ok(Date.now() < expires);
  assert.deepEqual(claim(), original);
  assert.deepEqual(prefix(), entered);
  assertSends(f, sent);

  // Only the saved owner's real lease determines when reconciliation is eligible.
  await pause(Math.max(0, expires - Date.now()) + 50);
  assert.ok(Date.now() >= expires);
  assert.deepEqual(claim(), original);
  const replay = cancel ? f.phase('resume-cancelled', {attachOriginal: true}) : f.phase('reconcile-crashed');
  assert.deepEqual(prefix(), entered);
  return replay;
}

// Each case has its own Store and HTTPS listener. Overlap the real lease waits.
describe('signed Model claim recovery', {concurrency: true}, () => {
  const transport = 'https';
  test(`public Model ${transport}: cancellation retains a sent unknown across restart`, async t => {
    const f = await fixture(t, {transport, count: 3, permitCancellation: true, assertModelInputReleased: true});
    const waiting = f.phase('wait');
    assertInputReleased(waiting);
    f.phase('approve-crash-unknown', {}, 77);
    assertSends(f, ['alpha', 'bravo']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
    const cancelled = await resumeClaimedModel(f, waiting, ['alpha', 'bravo'], {cancel: true});
    assert.equal(cancelled.observations.some(({name}) => name === 'physical_start_reserved'), false,
      'reopening to cancel must not start new work');
    assertSameRun(waiting, cancelled);
    assert.equal(cancelled.status, 'needs_reconciliation');
    assertSends(f, ['alpha', 'bravo']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
    const replay = f.phase('resume');
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'needs_reconciliation');
    assertSends(f, ['alpha', 'bravo']);
    assert.equal(combinedWaitingClosure(f, waiting.ref).acceptedCancellations, 1);
  });

  test(`public Model ${transport}: saved partial process crash resumes only unsent calls`, async t => {
    const f = await fixture(t, {transport, count: 3, assertModelInputReleased: true});
    const waiting = f.phase('wait');
    assertInputReleased(waiting);
    const crash = f.phase('approve-crash-saved', {}, 77);
    assertSameRun(waiting, crash);
    assert.equal(crash.boundary, 'infer_model_settlement_committed');
    assertSends(f, ['alpha']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'Unsent', 'Unsent']);
    // Store and settlement share one COMMIT. The fixture stops inside that
    // COMMIT, before the common driver acknowledges the response to Model.
    const first = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
      waiting.ref.runDefinitionCid, 3).calls[0];
    const saved = first();
    assert.equal(saved.kind, 'saved');
    assert.deepEqual(crash.detail, {slot: 0, runDefinitionCid: waiting.ref.runDefinitionCid,
      attemptCid: saved.attemptCid});
    const replay = await resumeClaimedModel(f, waiting, ['alpha']);
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'succeeded');
    assert.deepEqual(replay.rows, expectedRows(3));
    assert.deepEqual(first(), saved);
    assertSends(f, ['alpha', 'bravo', 'charlie']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'SavedSuccess', 'SavedSuccess']);
  });

  for (const onNonSuccess of ['outcomes', 'fail']) {
    test(`public Model ${transport}: saved/unknown/unsent crash preserves uncertainty under ${onNonSuccess}`, async t => {
      const f = await fixture(t, {transport, count: 3, onNonSuccess});
      const waiting = f.phase('wait');
      f.phase('approve-crash-unknown', {}, 77);
      assertSends(f, ['alpha', 'bravo']);
      assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
      const replay = await resumeClaimedModel(f, waiting, ['alpha', 'bravo']);
      assertSameRun(waiting, replay);
      assert.equal(replay.status, 'needs_reconciliation');
      assert.equal(replay.rows, undefined);
      assertSends(f, onNonSuccess === 'outcomes' ? ['alpha', 'bravo', 'charlie'] : ['alpha', 'bravo']);
      assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown',
        onNonSuccess === 'outcomes' ? 'SavedSuccess' : 'Unsent']);
      const again = f.phase('resume-again');
      assertSameRun(waiting, again);
      assert.equal(again.status, 'needs_reconciliation');
      assertSends(f, onNonSuccess === 'outcomes' ? ['alpha', 'bravo', 'charlie'] : ['alpha', 'bravo']);
    });
  }
});

{
  const transport = 'https';
  test(`public Model ${transport}: delegated preparation remains refused before a Run exists`, async t => {
    const f = await fixture(t, {transport});
    const refused = f.phase('preparation-delegate');
    assert.equal(refused.ref, undefined);
    assert.deepEqual(refused.submissionRef, f.read('delegated-submission.json'));
    const reopened = f.phase('preparation-delegate');
    assert.equal(reopened.ref, undefined);
    assert.deepEqual(reopened.submissionRef, refused.submissionRef);
    const journal = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
    try {
      const rows = journal.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
      for (const name of ['client_runs', 'client_submitted_intents', 'client_submission_names', 'client_model_call_ordinals']) {
        assert.equal(rows.get(name).n, 0, name);
      }
    } finally {journal.close();}
    assertSends(f, []);
  });

  // run_checkpoint_wbtest.mbt holds the original producer across cancellation
  // and proves its return before cold stop confirmation. A process exit alone
  // cannot attest to that return (protocols/run.md, client-cancellation-stop-evidence).
  test(`public Model ${transport}: cancellation of a waiting Run fences all sends across restart`, async t => {
    const f = await fixture(t, {transport, adopted: true, permitCancellation: true});
    const waiting = f.phase('wait');
    assert.equal(waiting.status, 'waiting_checkpoint');
    assertSends(f, []);
    const cancelled = f.phase('cancel', {attachOriginal: true});
    assertSameRun(waiting, cancelled);
    assert.equal(cancelled.status, 'cancelled');
    assert.equal(cancelled.control.physical_stop, 'confirmed');
    assert.equal(cancelled.resultAvailable, false);
    assertSends(f, []);
    const replay = f.phase('resume', {attachOriginal: true});
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'cancelled');
    assert.deepEqual(replay.control, cancelled.control);
    assert.equal(replay.resultAvailable, false);
    assertSends(f, []);
    const closed = combinedWaitingClosure(f, waiting.ref);
    assert.equal(closed.status, 'cancelled');
    assert.ok(closed.cancelHead);
    assert.equal(closed.cancellations, 1);
    assert.equal(closed.pending, 0);
    assert.equal(closed.entries, 0);
    assert.equal(closed.resolutionCid, null);
    assert.equal(closed.resumeIntent, null);
  });

  for (const commitLoss of ['before', 'after']) {
    // The still-running producer boundary is exercised in run_checkpoint_wbtest.mbt.
    test(`public Model ${transport}: original cancellation survives ${commitLoss} final COMMIT reply loss`, async t => {
      const f = await fixture(t, {transport, commitLoss, permitCancellation: true});
      const waiting = f.phase('wait');
      const lost = f.phase('cancel-commit-loss');
      assertSameRun(waiting, lost);
      assert.equal(lost.cancellationRecovery.unknownCode, 'CancellationUnknown');
      const cancelRef = f.read('cancel-ref.json');
      assert.equal(cancelRef.cancelId, 'model-commit-original-cancel');
      const custody = () => combinedWaitingClosure(f, waiting.ref);
      const snapshot = custody();
      assert.equal(snapshot.cancellations, commitLoss === 'after' ? 1 : 0);
      assert.equal(Boolean(snapshot.cancelHead), commitLoss === 'after');
      const expected = commitLoss === 'before' ? {kind: 'unknown', cancelRef}
        : {kind: 'found', cancellation: {ref: waiting.ref, cancelRef,
          kind: 'accepted', revision: cancelRef.expectedRevision + 1}};
      assert.deepEqual(lost.cancellationRecovery.first, expected);
      assert.deepEqual(lost.cancellationRecovery.second, expected);
      if (commitLoss === 'after') {
        assert.equal(lost.status, 'cancelled', 'committed cancellation stops the live Run without resend');
        assert.equal(lost.control.cancellation_requested, true);
        assert.equal(lost.control.physical_stop, 'confirmed');
        assert.equal(snapshot.status, 'cancelled');
        assert.equal(snapshot.pending, 0);
      } else {
        assert.equal(lost.control.cancellation_requested, false);
        assert.equal(snapshot.status, 'waiting_checkpoint');
        assert.equal(snapshot.pending, 1);
      }
      assert.deepEqual(combinedModelCalls(f, 1), ['Unsent']);
      assertSends(f, []);
      const lookup = f.phase('lookup-cancel-commit-loss');
      assertSameRun(waiting, lookup);
      assert.deepEqual(lookup.cancellationRecovery.first, expected);
      assert.deepEqual(lookup.cancellationRecovery.second, expected);
      assert.deepEqual(custody(), snapshot, 'exact lookup cannot finish, rewrite or resend cancellation');
      assert.deepEqual(combinedModelCalls(f, 1), ['Unsent']);
      assertSends(f, []);
    });
  }

  for (const commitLoss of ['before', 'after']) {
    test(`public Model ${transport}: sent unknown retains original cancellation after ${commitLoss} final COMMIT reply loss`, async t => {
      const f = await fixture(t, {transport, commitLoss, immediate: true, permitCancellation: true});
      const entered = f.phase('sent-unknown', {providerReplyLoss: 'crash'}, 77);
      assert.equal(entered.boundary, 'provider_response_lost');
      // The send process exits before it can observe public Run state. Bind
      // its captured ref to the already-written original inventory, rather
      // than inventing a state response for the crashed process.
      const original = {ref: entered.ref, runId: JSON.parse(readCombinedModelRun(f).run_definition).run_id};
      assert.equal(typeof original.runId, 'string');
      assertSends(f, ['alpha']);
      assert.deepEqual(combinedModelCalls(f, 1, true), ['EnteredUnknown']);
      const lost = f.phase('cancel-commit-loss', {providerReplyLoss: 'crash'});
      assertSameRun(original, lost);
      assert.equal(lost.status, 'needs_reconciliation', 'unresolved call cannot become cancelled');
      const cancelRef = f.read('cancel-ref.json');
      const expected = commitLoss === 'before' ? {kind: 'unknown', cancelRef}
        : {kind: 'found', cancellation: {ref: original.ref, cancelRef,
          kind: 'accepted', revision: cancelRef.expectedRevision + 1}};
      assert.deepEqual(lost.cancellationRecovery.first, expected);
      assert.deepEqual(lost.cancellationRecovery.second, expected);
      const snapshot = directModelCancellationCustody(f);
      assert.equal(Boolean(snapshot.head), commitLoss === 'after');
      assert.equal(snapshot.rows.filter(row => row.namespace === 'client_cancellations').length,
        commitLoss === 'after' ? 1 : 0);
      assert.deepEqual(combinedModelCalls(f, 1, true), ['EnteredUnknown']);
      const lookup = f.phase('lookup-cancel-commit-loss', {expectedModelUnknown: true});
      assertSameRun(original, lookup);
      assert.equal(lookup.status, 'needs_reconciliation');
      assert.deepEqual(lookup.cancellationRecovery.first, expected);
      assert.deepEqual(lookup.cancellationRecovery.second, expected);
      assert.deepEqual(directModelCancellationCustody(f), snapshot,
        'lookup cannot rewrite the original cancellation or settle an unknown provider response');
      assertSends(f, ['alpha']);
    });
  }

  for (const [count, label] of [[1, 'one saved response'], [2, 'two saved responses']]) {
    test(`public Model ${transport}: cancellation after ${label} retains ${count === 1 ? 'it' : 'both'} and prevents later sends`, async t => {
      const f = await fixture(t, {transport, count: 3, permitCancellation: true, cancelAfterSaved: count});
      const waiting = f.phase('wait');
      const cancelled = f.phase('approve-cancel-saved');
      assertSameRun(waiting, cancelled);
      assert.equal(cancelled.cancellation?.kind, 'accepted');
      assert.equal(cancelled.status, 'cancelled');
      assert.equal(cancelled.control.physical_stop, 'confirmed');
      const sent = ['alpha', 'bravo'].slice(0, count);
      assertSends(f, sent);
      const states = Array.from({length: 3}, (_, i) => i < count ? 'SavedSuccess' : 'Unsent');
      assert.deepEqual(combinedModelCalls(f, 3), states);
      const captures = sent.map((_, i) => combinedModelEvidence(f, i, 'model_slot_capture'));
      const cold = f.phase('resume', {attachOriginal: true});
      assertSameRun(waiting, cold);
      assert.equal(cold.status, 'cancelled');
      assert.equal(cold.control.physical_stop, 'confirmed');
      assert.deepEqual(combinedModelCalls(f, 3), states);
      assert.deepEqual(sent.map((_, i) => combinedModelEvidence(f, i, 'model_slot_capture')), captures);
      assertSends(f, sent);
    });
  }

  test(`public Model ${transport}: expired Checkpoint cannot cause a provider send after restart`, async t => {
    const f = await fixture(t, {transport, modelAuthorizationLimits: {checkpoint_ttl_ms: 1000}});
    const waiting = f.phase('wait', {checkpointNowMs: Date.now()});
    const {checkpointCid, checkpointId} = waiting.summary;
    const before = waitingModelReviewCustody(f, checkpointCid);
    assert.ok(before.ciphertext.bytes > 0);
    assert.deepEqual({...before.capacity}, {bytes: before.ciphertext.bytes, objects: 1});
    assert.equal(before.marker, undefined);
    const checkpointNowMs = Date.parse(waiting.summary.expiresAt) + 1;
    const replay = f.phase('probe-expired-review', {checkpointNowMs});
    assertSameRun(waiting, replay);
    assert.equal(replay.status, 'cancelled');
    assertSends(f, []);
    const closed = combinedWaitingClosure(f, waiting.ref);
    assert.equal(closed.status, 'cancelled');
    assert.ok(Date.parse(closed.updatedAt) >= Date.parse(waiting.summary.expiresAt));
    assert.equal(closed.resolutionCid, null);
    assert.equal(closed.cancelHead, null);
    assert.equal(closed.cancellations, 0);
    assert.equal(closed.pending, 0);
    assert.equal(closed.entries, 0);
    assert.equal(closed.resumeIntent, null);
    const after = waitingModelReviewCustody(f, checkpointCid);
    assert.equal(after.ciphertext, undefined);
    assert.equal(after.capacity, undefined);
    assert.deepEqual({...after.marker}, {revision: 0, body: 'expired\n' + checkpointId});
  });
}

// registered-checkpoint-changed-route and its HTTPS counterpart change the actual route.
// The old providerRevision only labelled a log. Intent conflicts and resume revalidation
// are distinct under docs/spec/execution.md:1607–1633 and 2090–2127.

for (const corruption of ['additional capacity row', 'missing Entry', 'settlement without Entry']) {
  test(`public Model local: rejects a resumed predecessor with ${corruption}`, async t => {
    const f = await fixture(t, {count: 3, onNonSuccess: 'outcomes'});
    const waiting = f.phase('wait');
    const crashed = f.phase('approve-crash-unknown', {}, 77);
    assertSameRun(waiting, crashed);
    assert.equal(crashed.boundary, 'provider_response_lost');
    assertSends(f, ['alpha', 'bravo']);
    assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
    const claim = JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent);
    assert.equal(claim.state, 'claimed');
    const expires = Number(claim.lease_expires_ms);
    assert.ok(Number.isSafeInteger(expires) && Date.now() < expires);
    const journal = join(f.root, 'host', 'state', 'client.sqlite3');
    const snapshot = () => modelJournalSnapshot(journal);
    const db = new DatabaseSync(journal);
    try {
      if (corruption === 'additional capacity row') {
        const reservation = db.prepare(`UPDATE actql_capacity SET reserved_objects = reserved_objects + 1
          WHERE namespace = 'client_model_call_originals'`).run();
        const usage = db.prepare(`UPDATE actql_capacity_usage SET reserved_objects = reserved_objects + 1
          WHERE namespace = 'client_model_call_originals'`).run();
        assert.ok(reservation.changes > 0);
        assert.equal(usage.changes, 1);
      } else {
        const tail = corruption === 'missing Entry' ? '%:1' : '%:0';
        const pointer = db.prepare("SELECT CAST(body AS TEXT) AS attempt FROM actql_records WHERE namespace = 'client_model_call_ordinals' AND record_key LIKE ?").get(tail);
        assert.ok(pointer);
        const result = db.prepare("DELETE FROM actql_records WHERE namespace = 'client_model_call_originals' AND record_key = ?").run(pointer.attempt);
        assert.equal(result.changes, 1);
      }
    } finally {db.close();}
    assert.deepEqual(JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent), claim);
    const corrupted = snapshot();
    const refused = f.phase('resume-refusal', {attachOriginal: true, checkpointNowMs: expires + 1});
    assertSameRun(waiting, refused);
    assert.equal(refused.refusal, 'RunStateObservationUnavailable');
    assert.ok(Number.isSafeInteger(crashed.pid) && Number.isSafeInteger(refused.pid));
    assert.notEqual(refused.pid, crashed.pid);
    assert.deepEqual(JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent), claim);
    assert.equal(snapshot(), corrupted, 'Recovery must leave the Run and corrupt saved originals untouched');
    assertSends(f, ['alpha', 'bravo']);
    t.diagnostic(JSON.stringify({refusal: refused.refusal, physicalStop: refused.control.physical_stop,
      revision: refused.control.revision, additionalSends: 0, savedOriginalsUnchanged: true}));
  });
}

test('public Model local: a separate connection can describe the original Result immediately after wait', async t => {
  // Adopt the same held-provider profile used by the Host-close comparison
  // before the original checkpoint is saved.
  const f = await fixture(t, {transport: 'local', onNonSuccess: 'fail', holdApprovalReply: false});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assertSends(f, []);

  const approved = f.phase('approve-shared-observer', {attachOriginal: true});
  assertSameRun(waiting, approved);
  assert.equal(approved.resolution.results[0].status, 'committed');
  assert.equal(approved.status, 'succeeded');
  assert.equal(approved.control.physical_stop, 'confirmed');
  assert.deepEqual(approved.columns.map(({name}) => name), ['id', 'outcome', 'value']);
  assert.deepEqual(approved.rows, expectedRows());
  assertSends(f, ['alpha']);

  const cold = f.phase('host-close-cold', {attachOriginal: true});
  assertSameRun(waiting, cold);
  assert.ok(Number.isSafeInteger(approved.pid) && Number.isSafeInteger(cold.pid));
  assert.notEqual(cold.pid, approved.pid);
  assert.equal(cold.status, 'succeeded');
  assert.equal(cold.control.physical_stop, 'confirmed');
  assert.deepEqual(cold.rows, approved.rows);
  assertSends(f, ['alpha']);
  t.diagnostic(JSON.stringify({runId: approved.runId, waitSince: approved.waitSince,
    returnedRevision: approved.control.revision, coldPid: cold.pid, extraSends: 0}));
});

for (const transport of ['local', 'https']) {
  for (const holdApprovalReply of [false, true]) {
    test(`public Model ${transport}: Host close returns approved Work when the provider ${holdApprovalReply ? 'does not reply' : 'replies'}`, async t => {
      const f = await fixture(t, {transport, adopted: true, onNonSuccess: 'fail', holdApprovalReply});
      const waiting = f.phase('wait');
      assert.equal(waiting.status, 'waiting_checkpoint');
      assertSends(f, []);
      const closed = f.phase('approve-host-close');
      assertSameRun(waiting, closed);
      assert.equal(closed.resolution.results[0].status, 'committed');
      assert.equal(closed.responseFinished, !holdApprovalReply);
      assertSends(f, ['alpha']);
      const cold = f.phase('host-close-cold');
      assertSameRun(waiting, cold);
      assert.equal(cold.control.cancellation_requested, false);
      assert.equal(cold.control.physical_stop, 'confirmed');
      assert.equal(cold.status, holdApprovalReply ? 'needs_reconciliation' : 'succeeded');
      assert.equal(cold.resultAvailable, !holdApprovalReply);
      assert.deepEqual(cold.rows, holdApprovalReply ? undefined : expectedRows());
      if (holdApprovalReply) {
        assert.ok(closed.providerReturnMs < 6000, 'Host stop returns the held exchange before its own deadline');
      }
      assertSends(f, ['alpha']);
    });
  }

  test(`public Model ${transport}: successful cleanup advances the original control revision once`, async t => {
    const f = await fixture(t, {transport, immediate: true, adopted: true});
    const completed = f.phase('ordinary-model-stop');
    assert.deepEqual(completed.rows, expectedRows());
    assertSends(f, ['alpha']);
    const cold = f.phase('ordinary-model-stop-cold');
    assertSameRun(completed, cold);
    assert.deepEqual(cold.control, completed.control);
    assert.deepEqual(cold.rows, completed.rows);
    assertSends(f, ['alpha']);
  });
}

test('public Model https: closing a saved Result survives withdrawal of its Account', async t => {
  const f = await fixture(t, {transport: 'https', immediate: true, adopted: true, withdrawAccountAfterSave: true});
  const completed = f.phase('ordinary-model-stop');
  assert.deepEqual(completed.rows, expectedRows());
  assertSends(f, ['alpha']);
  const cold = f.phase('ordinary-model-stop-cold');
  assertSameRun(completed, cold);
  assert.deepEqual(cold.control, completed.control);
  assert.deepEqual(cold.rows, completed.rows);
  assertSends(f, ['alpha']);
});

for (const transport of ['local', 'https']) {
  test(`public Model ${transport}: terminal cancellation checks current run/cancel before returning the original receipt`, async t => {
    for (const permitCancellation of transport === 'local' ? [false, true] : [true]) {
      const f = await fixture(t, {transport, immediate: true, adopted: true, permitCancellation});
      const report = f.phase('ordinary-owner-cancel');
      assert.equal(report.status, 'succeeded');
      assert.equal(report.cancellation, permitCancellation ? 'already_terminal' : 'refused');
      assertSends(f, ['alpha']);
    }
  });
}

test('public Model: immediate Allow partial crash uses the same journal and never repeats its saved send', async t => {
  const f = await fixture(t, {immediate: true, count: 3});
  const lost = f.phase('immediate-crash-saved', {}, 77);
  assertSends(f, ['alpha']);
  const before = readCombinedModelRun(f);
  assert.equal(before.checkpoint, null);
  assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'Unsent', 'Unsent']);
  const replay = f.phase('resume');
  assert.deepEqual(replay.ref, lost.ref);
  assert.equal(replay.runId, JSON.parse(before.run_definition).run_id);
  assert.equal(replay.status, 'succeeded');
  assert.deepEqual(replay.rows, expectedRows(3));
  assertSends(f, ['alpha', 'bravo', 'charlie']);
});

test('public Model https: cold start resumes distinct Runs after a batch answer without resending', async t => {
  const f = await fixture(t, {transport: 'https', resumeAfterAnswer: false});
  const batch = f.phase('cold-batch-answers', {}, 77);
  assert.equal(batch.boundary, 'model-batch-answers-committed');
  assert.deepEqual(batch.detail.map(answer => answer.status), ['resuming', 'resuming', 'cancelled']);
  assertSends(f, []);

  const originals = f.read('cold-batch-runs.json');
  assert.equal(new Set(originals.map(run => run.runId)).size, 3);
  const expected = originals.map((run, index) => ({...run, status: index < 2 ? 'succeeded' : 'cancelled'}));
  const sends = () => f.lines('provider-calls.jsonl').map(call => call.text).sort();
  assert.deepEqual(f.phase('cold-batch-reopen').runs, expected);
  assert.deepEqual(sends(), ['alpha', 'bravo']);
  const replay = f.phase('cold-batch-replay');
  assert.deepEqual(replay.runs, expected);
  assert.deepEqual(replay.resolution.results.map(({checkpointCid, resolutionCid, status}) =>
    ({checkpointCid, resolutionCid, status})), batch.detail.map(({checkpointCid, resolutionCid}) =>
    ({checkpointCid, resolutionCid, status: 'duplicate'})));
  assert.deepEqual(sends(), ['alpha', 'bravo']);
});

test('public Source and Model local: Project files survive approval and cold reopen', async t => {
  const f = await fixture(t, {projectFiles: true, observeSourceModelBoundary: true});
  mkdirSync(join(f.root, 'data'));
  writeFileSync(join(f.root, 'data', 'alpha'), 'Project Source input\n');
  writeFileSync(join(f.root, 'actql.config.json'), JSON.stringify({
    version: 'actql-config/0.1', connectors: 'connectors.json',
  }));
  writeFileSync(join(f.root, 'connectors.json'), JSON.stringify({
    version: 'actql-connectors/0.1',
    connections: {files: {connector: 'local', root: '../../data', tables: {}}},
  }));

  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.source.sourceReadSessions, 1);
  assertSends(f, []);

  renameSync(join(f.root, 'data', 'alpha'), join(f.root, 'retired-alpha'));
  const approved = f.phase('approve');
  assertSameRun(waiting, approved);
  assert.equal(approved.status, 'succeeded');
  assert.equal(approved.source.sourceReadSessions, 0);
  assert.deepEqual(approved.rows, expectedRows());
  assert.deepEqual(approved.projectFiles, waiting.projectFiles);
  assertSends(f, ['alpha']);

  const cold = f.phase('resume');
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'succeeded');
  assert.equal(cold.source.sourceReadSessions, 0);
  assert.deepEqual(cold.rows, approved.rows);
  assert.deepEqual(cold.projectFiles, waiting.projectFiles);
  assertSends(f, ['alpha']);
  for (const [phase, report] of [['wait', waiting], ['approve', approved], ['resume', cold]]) {
    t.diagnostic(JSON.stringify({phase, sourceAcquisitions: report.source.sourceReadSessions,
      modelSends: report.calls, databases: report.databases}));
    assert.deepEqual(report.databases, {combined: 1, legacy: []});
    assert.deepEqual(report.journal, {runs: 2, dispatchReservations: 2, physicalReservations: 2});
  }
});

async function projectListingModelFixture(t, classification, projectWithDeclaredFile = false, largeListing = false) {
  const {readPackedAcceptedRuns} = await import('../../scripts/fixtures/packed-query-journal.mjs');
  const filename = `model-input-${randomUUID()}.txt`;
  const f = await fixture(t, {projectFiles: true, projectWithDeclaredFile,
    projectModelPath: filename, largeListing, inputTexts: [filename]});
  mkdirSync(join(f.root, 'data'));
  if (largeListing) {
    // Keep one eligible Model input and the complete 256-member Source inventory.
    for (let i = 1; i < 256; i++) writeFileSync(join(f.root, 'data', 'unselected-' + i + '.txt'), '');
  }
  writeFileSync(join(f.root, 'data', filename), 'Original project listing input\n');
  writeFileSync(join(f.root, 'actql.config.json'), JSON.stringify({
    version: 'actql-config/0.1', connectors: 'connectors.json',
  }));
  writeFileSync(join(f.root, 'connectors.json'), JSON.stringify({
    version: 'actql-connectors/0.1',
    connections: {files: {connector: 'local', root: './data', tables: {},
      ...(classification === undefined ? {} : {resourceClassifications: {files: classification}})}},
  }));
  return {f, filename, acceptedRuns: () => readPackedAcceptedRuns(join(f.root, 'host'))};
}

function projectListingModelOriginal(f) {
  const run = readCombinedModelRun(f);
  const original = JSON.parse(run.local_run_policy_originals);
  const definition = JSON.parse(run.run_definition);
  const publication = JSON.parse(run.publication_policy_originals);
  const adoptedPolicy = readFileSync(join(f.root, 'host', 'source', 'model-data.json'));
  assert.equal(publication.root_policy_cid, `sha256:${createHash('sha256').update(adoptedPolicy).digest('hex')}`);
  const source = publication.bodies.filter(({kind, body}) =>
    kind === 'data_policy' && JSON.parse(body).version === 'actql-source-response-policy/0.1');
  assert.equal(source.length, 1);
  const response = JSON.parse(source[0].body);
  assert.equal(response.source_ref, 'connector://files/files#records');
  assert.equal(response.classification, 'internal');
  assert.ok(publication.bodies.some(({kind, cid}) =>
    kind === 'source_view_contract' && cid === response.source_view_contract_cid));
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const {body} = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'client_local_settings' AND record_key = 'project-source-selection'`).get();
    const {payload} = JSON.parse(Buffer.from(body));
    const {connections_cid} = JSON.parse(Buffer.from(payload, 'base64'));
    assert.equal(original.project_source_selection_cid, connections_cid);
  } finally {database.close();}
  const cids = {
    selection: original.project_source_selection_cid,
    plan: definition.compiled_plan_cid,
    policy: publication.root_policy_cid,
    view: response.source_view_contract_cid,
  };
  for (const cid of Object.values(cids)) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
  return cids;
}

for (const withDeclaredFile of [false, true]) {
  const suffix = withDeclaredFile ? ' with a separate declared File' : '';
  test(`public Source and Model local: LIST_FILES supplies one signed Model on the same Run${suffix}`, async t => {
    await checkSignedProjectListingModel(t, withDeclaredFile);
  });
}

test('public Source and Model local: signed INFER resumes from 256 LIST_FILES reports in another process', async t => {
  await checkSignedProjectListingModel(t, false, true);
});

async function checkSignedProjectListingModel(t, withDeclaredFile, largeListing = false) {
  const {f, filename, acceptedRuns} = await projectListingModelFixture(t, 'internal', withDeclaredFile, largeListing);

  const preview = f.phase('project-listing-policy');
  assert.match(preview.listingView, /^sha256:[a-f0-9]{64}$/);
  assert.equal(preview.source.sourceReadSessions, 0);
  assertSends(f, []);
  const waiting = f.phase('wait', {projectListingView: preview.listingView});
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.summary.kind, 'model_invocation');
  assert.equal(waiting.source.sourceReadSessions, 1);
  assertSends(f, []);
  assert.equal(acceptedRuns(), 1);
  const original = projectListingModelOriginal(f);
  renameSync(join(f.root, 'data', filename), join(f.root, 'data', 'renamed.txt'));

  const approved = f.phase('approve');
  assertSameRun(waiting, approved);
  assert.equal(approved.status, 'succeeded');
  assert.equal(approved.source.sourceReadSessions, 0);
  assert.deepEqual(approved.rows, [{...expectedRows()[0], id: filename}]);
  assert.equal(acceptedRuns(), 1);
  assert.deepEqual(projectListingModelOriginal(f), original);
  assertSends(f, [filename]);

  const cold = f.phase('resume');
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'succeeded');
  assert.equal(cold.source.sourceReadSessions, 0);
  assert.deepEqual(cold.rows, approved.rows);
  assert.equal(acceptedRuns(), 1);
  assert.deepEqual(projectListingModelOriginal(f), original);
  for (const {pid} of [waiting, approved, cold]) assert.ok(Number.isSafeInteger(pid));
  assert.equal(new Set([waiting.pid, approved.pid, cold.pid]).size, 3);
  assertSends(f, [filename]);
}

test('public Source and Model local: an unclassified LIST_FILES input sends no Model request', async t => {
  const {f, acceptedRuns} = await projectListingModelFixture(t);
  const first = f.phase('project-listing-refused');
  assert.equal(acceptedRuns(), 0);
  const cold = f.phase('project-listing-refused-cold');
  assert.notEqual(first.pid, cold.pid);
  assert.equal(first.problem, 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN');
  assert.equal(cold.problem, first.problem);
  assert.deepEqual(cold.submissionRef, first.submissionRef);
  assert.equal(first.source.sourceReadSessions, 0);
  assert.equal(cold.source.sourceReadSessions, 0);
  assert.equal(acceptedRuns(), 0);
  assertSends(f, []);
});

test('public Source and Model local: signed resume uses the captured Source on the same Run', async t => {
  const f = await fixture(t, {transport: 'local', acquired: true, leaseMs: 60_000});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.source.sourceReadSessions, 1);
  assertSends(f, []);

  const approved = f.phase('approve', {changeSource: true});
  assertSameRun(waiting, approved);
  assert.equal(approved.status, 'succeeded');
  assert.deepEqual(approved.rows, expectedRows(1, true));
  assert.equal(approved.source.sourceReadSessions, 0);
  assert.equal(approved.calls, 1);
  assertSends(f, ['alpha']);
  const cold = f.phase('resume');
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'succeeded');
  assert.deepEqual(cold.rows, approved.rows);
  assert.equal(cold.source.sourceReadSessions, 0);
  assertSends(f, ['alpha']);
});

for (const transport of ['local', 'https']) {
  test(`public Source and Model ${transport}: independent approval retains one Run across restart`, async t => {
    const f = await fixture(t, {transport, acquired: true, observeSourceModelBoundary: true,
      modelMetadataPeer: transport === 'https'});
    const combined = {combined: 1, legacy: []};
    const once = {runs: 1, dispatchReservations: 1, physicalReservations: 1};
    const waiting = f.phase('wait');
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(waiting.summary.kind, 'model_invocation');
    assert.equal(waiting.source.sourceReadSessions, 1);
    assertSends(f, []);
    assert.deepEqual(waiting.databases, combined);
    assert.deepEqual(waiting.journal, once);
    const retained = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
    assert.ok(retained.holding?.bytes > 0);
    assert.deepEqual({...retained.capacity}, {bytes: retained.holding.bytes, objects: 1});
    const readers = ['foreign-scope', ...(transport === 'https' ? ['foreign-principal'] : [])];
    for (const sourceCaptureReadAs of readers) {
      const refusal = f.phase('probe-waiting', {sourceCaptureReadAs});
      assert.equal(refusal.calls, 0);
      assert.equal(refusal.source.sourceReadSessions, 0);
      assert.deepEqual(waitingModelSourceCustody(f, waiting.ref.runDefinitionCid), retained);
    }
    const approved = f.phase('approve', {changeSource: true});
    assertSameRun(waiting, approved);
    assert.equal(approved.status, 'succeeded');
    assert.deepEqual(approved.rows, expectedRows(1, true));
    assert.equal(approved.source.sourceReadSessions, 0);
    assertSends(f, ['alpha']);
    assert.deepEqual(approved.databases, combined);
    assert.deepEqual(approved.journal, once);
    const cold = f.phase('resume');
    assert.notEqual(cold.pid, waiting.pid);
    assertSameRun(waiting, cold);
    assert.equal(cold.status, 'succeeded');
    assert.equal(cold.control.physical_stop, 'confirmed');
    assert.deepEqual(cold.rows, expectedRows(1, true));
    assert.equal(cold.source.sourceReadSessions, 0);
    assertSends(f, ['alpha']);
    assert.deepEqual(cold.databases, combined);
    assert.deepEqual(cold.journal, once);
    const released = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
    assert.deepEqual(released, {holding: undefined, capacity: undefined});
    for (const sourceCaptureReadAs of readers) {
      const refusal = f.phase('probe-result', {sourceCaptureReadAs});
      assert.equal(refusal.calls, 1);
      assert.equal(refusal.source.sourceReadSessions, 0);
    }

    t.diagnostic(JSON.stringify({transport, sourceAcquisitions: [1, 0, 0],
      modelSends: [waiting.calls, approved.calls, cold.calls], retainedRuns: cold.journal.runs,
      databases: [waiting.databases, approved.databases, cold.databases],
      terminal: cold.status, physicalStop: cold.control.physical_stop, sourceBodyCounts: [retained, released].map(({holding}) => Number(holding !== undefined))}));
  });

  test(`public Source and Model ${transport}: denied Source refuses preparation before any Run or I/O`, async t => {
    const denied = await fixture(t, {transport, adopted: true, acquired: true,
      sourceDeny: true, observeSourceModelBoundary: true});
    const refusal = denied.phase('wait', {}, 1, 'SubmissionPreparationFailed');
    assert.equal(refusal.error.problem, 'ACTQL_E_ACCOUNT_DENIED');
    assert.equal(refusal.source.sourceReadSessions, 0);
    assert.equal(refusal.source.sourceReads, 0);
    assertSends(denied, []);
    assert.deepEqual(refusal.journal, {runs: 0, dispatchReservations: 0, physicalReservations: 0});
    assert.deepEqual(refusal.databases, {combined: 1, legacy: []});
  });

  test(`public Source and Model ${transport}: revoked approval cannot send after restart`, async t => {
    const options = {transport, acquired: true, observeSourceModelBoundary: true};
    const revoked = await fixture(t, options);
    const waiting = revoked.phase('wait');
    assert.equal(waiting.status, 'waiting_checkpoint');
    const holding = waitingModelSourceCustody(revoked, waiting.ref.runDefinitionCid);
    assert.ok(holding.holding?.bytes > 0);
    assert.deepEqual({...holding.capacity}, {bytes: holding.holding.bytes, objects: 1});
    if (transport === 'local') {
      // The adopted Account CID is part of the Local authority scope. A different
      // Account cannot answer this Checkpoint. HTTPS checks live revocation below.
      const file = join(revoked.root, 'host', 'state', 'account.json');
      const bytes = readFileSync(file);
      const account = JSON.parse(bytes);
      const grants = account.entries.filter(entry => entry.entry_id === 'model-infer');
      assert.equal(grants.length, 1);
      assert.equal(grants[0].outcome, 'delegate');
      grants[0].outcome = 'deny';
      const saved = savedModelOriginalRows(revoked);
      const pending = combinedWaitingClosure(revoked, waiting.ref);
      assert.equal(pending.pending, 1);
      assert.equal(pending.resolutionCid, null);
      assert.equal(pending.entries, 0);
      try {
        writeFileSync(file, JSON.stringify(account));
        // Rejection precedes Journal open. Compare the original rows in the
        // parent because the per-process counter requires an opened Journal.
        const blocked = revoked.phase('approve', {attachOriginal: true, observeSourceModelBoundary: false},
          1, 'LocalHostOpeningUnavailable');
        assert.deepEqual(blocked.ref, waiting.ref);
        assert.equal(blocked.state, undefined);
        assert.ok(!blocked.observations.some(event => event.name === 'physical_start_reserved'));
        assert.deepEqual(savedModelOriginalRows(revoked), saved);
        assertSends(revoked, []);
      } finally {
        writeFileSync(file, bytes);
      }
      const restored = revoked.phase('wait', {attachOriginal: true});
      assertSameRun(waiting, restored);
      assert.equal(restored.status, 'waiting_checkpoint');
      assert.deepEqual(restored.summary, waiting.summary);
      assert.deepEqual(restored.review, waiting.review);
      assert.equal(restored.source.sourceReadSessions, 0);
      assert.ok(!restored.observations.some(event => event.name === 'physical_start_reserved'));
      assert.deepEqual(restored.databases, {combined: 1, legacy: []});
      assert.deepEqual(combinedWaitingClosure(revoked, waiting.ref), pending);
      assert.deepEqual(waitingModelSourceCustody(revoked, waiting.ref.runDefinitionCid), holding);
      assert.deepEqual(savedModelOriginalRows(revoked), saved);
      assertSends(revoked, []);
      return;
    }
    const refused = revoked.phase('deny-infer-after-model-review');
    assertSameRun(waiting, refused);
    assert.equal(refused.status, 'failed');
    assert.equal(refused.checkpointCid, waiting.summary.checkpointCid);
    assert.ok(refused.deniedModelAccountReads > 0);
    assert.equal(refused.source.sourceReadSessions, 0);
    assertSends(revoked, []);
    assert.deepEqual(refused.databases, {combined: 1, legacy: []});
    const closed = combinedWaitingClosure(revoked, waiting.ref);
    assert.match(closed.resolutionCid, /^sha256:/u);
    assert.equal(closed.entries, 0);
    const cold = revoked.phase('host-close-cold', {attachOriginal: true});
    assertSameRun(waiting, cold);
    assert.equal(cold.status, 'failed');
    assert.equal(cold.control.physical_stop, 'confirmed');
    assert.equal(cold.resultAvailable, false);
    assert.equal(cold.source.sourceReadSessions, 0);
    assert.deepEqual(waitingModelSourceCustody(revoked, waiting.ref.runDefinitionCid), {holding: undefined, capacity: undefined});
    assert.deepEqual(combinedWaitingClosure(revoked, waiting.ref), closed);
    assertSends(revoked, []);
  });

  test(`public Source and Model ${transport}: expired signed approval cannot send after restart`, async t => {
    const expired = await fixture(t, {transport, acquired: true,
      observeSourceModelBoundary: true, signBeforeExpiry: true});
    const pending = expired.phase('wait');
    assert.equal(pending.status, 'waiting_checkpoint');
    const expiresAt = Date.parse(pending.summary.expiresAt);
    assert.ok(expiresAt > Date.parse(pending.summary.createdAt));
    const late = expired.phase('probe-expired-source-model-approval', {checkpointNowMs: expiresAt + 1});
    assertSameRun(pending, late);
    assert.equal(late.status, 'cancelled');
    assert.deepEqual(late.resolution.results, [{
      checkpointCid: pending.summary.checkpointCid, status: 'expired', reason: 'CheckpointExpired',
    }]);
    assert.equal(late.source.sourceReadSessions, 0);
    assertSends(expired, []);
    assert.deepEqual(late.databases, {combined: 1, legacy: []});
  });
}

for (const [transport, expireWaitingModel] of [['local', 'status'], ['https', 'wait']]) {
  test(`public Source and Model ${transport}: expire releases the waiting Source capture without restart`, async t => {
    const f = await fixture(t, {transport, acquired: true, observeSourceModelBoundary: true,
      expireWaitingModel,
      modelAuthorizationLimits: {checkpoint_ttl_ms: 6000}});
    const closed = f.phase('wait', {checkpointNowMs: Date.now()});
    assert.equal(closed.status, 'cancelled');
    assert.equal(closed.control.physical_stop, 'confirmed');
    assert.equal(closed.sourceHeld.length, 3);
    assert.equal(closed.finalReservations.length, 3);
    assert.equal(closed.source.sourceReadSessions, 3);
    assertSends(f, []);
  });

  test(`public Source and Model ${transport}: expire retires cancelled unanswered Reviews on the open host`, async t => {
    const f = await fixture(t, {transport, acquired: true, permitCancellation: true,
      observeSourceModelBoundary: true, expireWaitingModel, expireCancelledModel: true,
      modelAuthorizationLimits: {checkpoint_ttl_ms: 6000}});
    const closed = f.phase('wait', {checkpointNowMs: Date.now()});
    assert.equal(closed.status, 'cancelled');
    assert.equal(closed.cancelledReviews, 3);
    assert.equal(closed.remaining.length, 6);
    assert.equal(closed.source.sourceReadSessions, 5);
    assertSends(f, []);
  });
}

for (const [finishWaitingModel, title] of [
  ['cancel', 'cancel releases the waiting Source capture without restart'],
  ['answer-expired', 'a signed expired answer releases the waiting Source capture without restart'],
]) {
  test(`public Source and Model local: ${title}`, async t => {
    const f = await fixture(t, {transport: 'local', acquired: true, permitCancellation: true,
      observeSourceModelBoundary: true, finishWaitingModel,
      modelAuthorizationLimits: {checkpoint_ttl_ms: 6000}});
    const closed = f.phase('wait');
    if (finishWaitingModel === 'cancel') assert.equal(closed.cancellation?.kind, 'accepted');
    assert.equal(closed.status, 'cancelled');
    assert.equal(closed.resultAvailable, false);
    assert.equal(closed.sourceCaptureReleased, true);
    assert.equal(closed.source.sourceReadSessions, 1);
    assertSends(f, []);
    if (finishWaitingModel === 'answer-expired') {
      const review = waitingModelReviewCustody(f, closed.checkpointCid);
      assert.equal(review.ciphertext, undefined);
      assert.equal(review.capacity, undefined);
      assert.equal(review.marker?.revision, 0);
      t.diagnostic('The original Review and its reservation were returned');
    }
    assert.equal(closed.control.physical_stop, 'confirmed');
  });
}

test('public Source and Model local: cold expiry retires the original waiting Source capture', async t => {
  const f = await fixture(t, {transport: 'local', acquired: true, observeSourceModelBoundary: true});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.source.sourceReadSessions, 1);
  const retained = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
  assert.ok(retained.holding?.bytes > 0);
  assert.deepEqual({...retained.capacity}, {bytes: retained.holding.bytes, objects: 1});
  assertSends(f, []);

  const afterExpiry = {checkpointNowMs: Date.parse(waiting.summary.expiresAt) + 1};
  for (const phase of ['probe-expired-review', 'host-close-cold']) {
    const expired = f.phase(phase, {...afterExpiry, attachOriginal: true});
    assert.notEqual(expired.pid, waiting.pid);
    assertSameRun(waiting, expired);
    assert.equal(expired.status, 'cancelled');
    assert.equal(expired.control.physical_stop, 'confirmed');
    assert.equal(expired.resultAvailable, false);
    assert.equal(expired.source.sourceReadSessions, 0);
    const released = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
    assert.deepEqual(released, {holding: undefined, capacity: undefined});
    assertSends(f, []);
    t.diagnostic(JSON.stringify({terminal: expired.status, physicalStop: expired.control.physical_stop, sourceBodyCounts: [retained, released].map(({holding}) => Number(holding !== undefined))}));
  }
});

test('public Source and Model local: a committed cancellation releases waiting Source custody on cold open', async t => {
  const f = await fixture(t, {transport: 'local', acquired: true, permitCancellation: true,
    observeSourceModelBoundary: true, commitLoss: 'after'});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.equal(waiting.source.sourceReadSessions, 1);
  const checkpoint = waiting.summary.checkpointCid;
  const retained = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
  const review = waitingModelReviewCustody(f, checkpoint);
  assert.ok(review.ciphertext?.bytes > 0);
  assert.deepEqual({...review.capacity}, {bytes: review.ciphertext.bytes, objects: 1});
  assert.ok(retained.holding && retained.holding.bytes > 0);
  assert.deepEqual({...retained.capacity}, {bytes: retained.holding.bytes, objects: 1});
  assertSends(f, []);

  const lost = f.phase('cancel-source-commit-loss-exit', {attachOriginal: true}, 77);
  assertSameRun(waiting, lost);
  assert.equal(lost.boundary, 'model-cancellation-commit-reply-lost');
  assert.equal(lost.detail.unknownCode, 'CancellationUnknown');
  assert.equal(lost.source.sourceReadSessions, 0);
  const cancelRef = f.read('cancel-ref.json');
  assert.deepEqual(lost.detail.cancelRef, cancelRef);
  assert.deepEqual(waitingModelSourceCustody(f, waiting.ref.runDefinitionCid), retained);
  const cancelled = combinedWaitingClosure(f, waiting.ref);
  assert.equal(cancelled.status, 'cancelled');
  assert.equal(cancelled.acceptedCancellations, 1);
  assert.equal(cancelled.pending, 0);
  assert.equal(cancelled.entries, 0);
  assert.equal(cancelled.resolutionCid, null);
  assertSends(f, []);

  const cold = f.phase('lookup-cancel-commit-loss');
  assert.ok(Number.isInteger(cold.pid) && Number.isInteger(lost.detail.pid));
  assert.notEqual(cold.pid, lost.detail.pid);
  assertSameRun(waiting, cold);
  const expected = {kind: 'found', cancellation: {ref: waiting.ref, cancelRef,
    kind: 'accepted', revision: cancelRef.expectedRevision + 1}};
  assert.deepEqual(cold.cancellationRecovery.first, expected);
  assert.deepEqual(cold.cancellationRecovery.second, expected);
  assert.equal(cold.status, 'cancelled');
  assert.equal(cold.control.physical_stop, 'confirmed');
  assert.equal(cold.resultAvailable, false);
  assert.equal(cold.source.sourceReadSessions, 0);
  const released = waitingModelSourceCustody(f, waiting.ref.runDefinitionCid);
  assert.deepEqual(released, {holding: undefined, capacity: undefined});
  t.diagnostic(JSON.stringify({terminal: cold.status, physicalStop: cold.control.physical_stop,
    sourceBodyCounts: [retained, released].map(({holding}) => Number(holding !== undefined))}));
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref), cancelled);
  assert.deepEqual(waitingModelReviewCustody(f, checkpoint), review);
  const afterExpiry = {checkpointNowMs: Date.parse(waiting.summary.expiresAt) + 1};
  const first = f.phase('probe-expired-review', afterExpiry);
  assertSameRun(waiting, first);
  assert.equal(first.status, 'cancelled');
  assert.equal(first.source.sourceReadSessions, 0);
  const retired = waitingModelReviewCustody(f, checkpoint);
  assert.equal(retired.ciphertext, undefined);
  assert.equal(retired.capacity, undefined);
  assert.deepEqual({...retired.marker}, {revision: 0, body: 'expired\n' + waiting.summary.checkpointId});
  const repeated = f.phase('probe-expired-review', afterExpiry);
  assertSameRun(waiting, repeated);
  assert.equal(repeated.status, 'cancelled');
  assert.equal(repeated.source.sourceReadSessions, 0);
  assert.deepEqual(waitingModelReviewCustody(f, checkpoint), retired);
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref), cancelled);
  assertSends(f, []);
});

test('public Model https: current infer denial fences an approved unsent scope on restart', async t => {
  const f = await fixture(t, {transport: 'https'});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assertSends(f, []);
  const before = savedCombinedModelContinuation(f, waiting.ref);
  const refused = f.phase('deny-infer-after-model-review');
  assertSameRun(waiting, refused);
  assert.equal(refused.checkpointCid, waiting.summary.checkpointCid);
  assert.ok(refused.deniedModelAccountReads > 0);
  assert.equal(refused.status, 'failed');
  assertSends(f, []);
  const cold = f.phase('host-close-cold', {attachOriginal: true});
  assertSameRun(refused, cold);
  assert.equal(cold.status, refused.status);
  assert.deepEqual(cold.control, refused.control);
  assert.deepEqual(combinedModelCalls(f, 1), ['Unsent']);
  assert.deepEqual(savedCombinedModelContinuation(f, waiting.ref), before);
  assertSends(f, []);
});

test('public Model https: removing the current infer grant fences an approved unsent scope', async t => {
  const f = await fixture(t, {transport: 'https'});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assertSends(f, []);
  const before = savedCombinedModelContinuation(f, waiting.ref);
  const refused = f.phase('deny-infer-after-model-review', {removeInferGrant: true});
  assertSameRun(waiting, refused);
  assert.equal(refused.checkpointCid, waiting.summary.checkpointCid);
  assert.ok(refused.deniedModelAccountReads > 0);
  assert.equal(refused.status, 'failed');
  const cold = f.phase('host-close-cold', {attachOriginal: true});
  assertSameRun(refused, cold);
  assert.equal(cold.status, 'failed');
  assert.deepEqual(cold.control, refused.control);
  assert.equal(cold.resultAvailable, false);
  assert.deepEqual(combinedModelCalls(f, 1), ['Unsent']);
  assert.deepEqual(savedCombinedModelContinuation(f, waiting.ref), before);
  assertSends(f, []);
});

test('public Model local: signed partial recovery preserves the original Checkpoint and settlement', async t => {
  const f = await fixture(t, {count: 3});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  const original = savedCombinedModelContinuation(f, waiting.ref);
  const checkpoint = () => JSON.parse(readCombinedModelRun(f).checkpoint);
  const artifact = checkpoint().checkpoint;
  assert.equal(JSON.parse(artifact).checkpoint_cid, waiting.summary.checkpointCid);
  assertSends(f, []);

  const stopped = f.phase('approve-crash-saved', {attachOriginal: true}, 77);
  assertSameRun(waiting, stopped);
  assert.equal(stopped.boundary, 'infer_model_settlement_committed');
  const approved = checkpoint();
  assert.equal(approved.checkpoint, artifact);
  const [answer] = f.read('model_invocation-signed.json');
  assert.deepEqual(JSON.parse(approved.verified_wire).resolution, JSON.parse(answer.resolutionWire));
  assert.deepEqual(savedCombinedModelContinuation(f, waiting.ref), original);
  const inventory = () => readOriginalModelCalls(join(f.root, 'host/state/client.sqlite3'),
    waiting.ref.runDefinitionCid, 3);
  const saved = inventory();
  assert.equal(saved.runId, waiting.runId);
  assert.deepEqual(saved.calls.map(call => call.kind), ['saved', 'unsent', 'unsent']);
  assert.equal(saved.calls[0].attemptCid, stopped.detail.attemptCid);
  assertSends(f, ['alpha']);

  const finished = await resumeClaimedModel(f, waiting, ['alpha']);
  assertSameRun(waiting, finished);
  assert.equal(finished.status, 'succeeded');
  assert.deepEqual(finished.rows, expectedRows(3));
  const settled = inventory();
  assert.deepEqual(settled.calls[0], saved.calls[0]);
  assert.deepEqual(settled.calls.map(call => call.kind), ['saved', 'saved', 'saved']);
  assertSends(f, ['alpha', 'bravo', 'charlie']);
  const cold = f.phase('host-close-cold', {attachOriginal: true});
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'succeeded');
  assert.equal(cold.control.physical_stop, 'confirmed');
  assert.deepEqual(cold.rows, finished.rows);
  assert.deepEqual(inventory(), settled);
  assertSends(f, ['alpha', 'bravo', 'charlie']);
});

test('public Model: a durable terminal contract violation fails the Run without a fabricated slot or resend', async t => {
  const f = await fixture(t, {immediate: true, combined: true, count: 3, usageOverflow: true});
  const failed = f.phase('immediate');
  assert.equal(failed.status, 'failed', JSON.stringify(failed));
  assertSends(f, ['alpha']);
  assertSavedModelFailure(f);
  const database = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
  try {
    const settlements = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'client_model_call_settlements'`).all();
    assert.equal(settlements.length, 1);
    const stored = JSON.parse(Buffer.from(settlements[0].body));
    assert.equal(stored.slot, 0);
    assert.ok(stored.evidence.some(leaf => leaf.role === 'model_attempt_outcome'));
    assert.ok(stored.evidence.some(leaf => leaf.role === 'model_slot_capture'));
    const entered = database.prepare(`SELECT count(*) AS count FROM actql_records
      WHERE namespace = 'client_model_call_originals'`).get();
    assert.equal(entered.count, 1, 'the remaining slots were never entered');
  } finally {database.close();}
  const replay = f.phase('resume');
  assertSameRun(failed, replay);
  assert.equal(replay.status, 'failed');
  assertSends(f, ['alpha']);
});


{
  const transport = 'https';
  test(`public Model ${transport}: a stopped scope prevents any send when a two-scope Run restarts`, async t => {
    const f = await fixture(t, {transport, immediate: true, combined: true, composed: true,
      count: 2, usageOverflowInput: 'second-alpha'});
    const stopped = f.phase('immediate-crash-saved', {}, 77);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    const sent = f.lines('provider-calls.jsonl').map(call => call.text);
    assert.ok(sent.includes('alpha'), 'the other scope sent a successful call');
    assert.equal(sent.at(-1), 'second-alpha');
    assert.ok(!sent.includes('second-bravo'), 'one slot in the stopped scope remains unsent');
    const db = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
    try {
      const index = db.prepare(`SELECT record_key, revision, length(body) AS bytes FROM actql_records
        WHERE namespace = 'client_model_call_scopes'`).all();
      assert.deepEqual(index.map(row => ({...row})), [
        {record_key: stopped.ref.runDefinitionCid, revision: 1, bytes: 284},
      ]);
      const settlement = db.prepare(`SELECT 1 AS present FROM actql_records
        WHERE namespace = 'client_model_call_settlements' AND record_key = ?`).get(stopped.detail.attemptCid);
      assert.equal(settlement?.present, 1, 'the overrun settlement survived the crash');
    } finally { db.close(); }
    let recovered;
    try { recovered = f.phase('resume'); }
    finally { assertSends(f, sent); }
    assertSameRun(stopped, recovered);
    assert.equal(recovered.status, 'failed', JSON.stringify(recovered));
    assert.equal(recovered.rows, undefined);
  });

  test(`public Model ${transport}: combined direct usage overrun fails once and remains failed after restart`, async t => {
    const options = {transport, immediate: true, combined: true, count: 3, usageOverflow: true};
    const f = await fixture(t, options);
    const failed = f.phase('immediate');
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.rows, undefined);
    assertSends(f, ['alpha']);
    const replay = f.phase('resume');
    assertSameRun(failed, replay);
    assert.equal(replay.status, 'failed', JSON.stringify(replay));
    assert.equal(replay.rows, undefined);
    assertSends(f, ['alpha']);
  });

  test(`public Model ${transport}: direct single Run retains a committed overrun on explicit resume`, async t => {
    const interrupted = await fixture(t, {transport, immediate: true, combined: true, count: 3, usageOverflow: true});
    const stopped = interrupted.phase('immediate-crash-saved', {}, 77);
    assert.equal(stopped.boundary, 'infer_model_settlement_committed');
    assertSends(interrupted, ['alpha']);
    const db = new DatabaseSync(join(interrupted.root, 'host/state/client.sqlite3'), {readOnly: true});
    try {
      const row = db.prepare(`SELECT record_key, body FROM actql_records
        WHERE namespace = 'client_model_call_settlements'`).get();
      assert.equal(row.record_key, stopped.detail.attemptCid);
      const proof = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.deepEqual(proof.evidence.map(leaf => leaf.role), ['model_call_attempt',
        'model_attempt_accounting', 'model_attempt_outcome', 'model_dispatch_authority',
        'model_slot_capture', 'model_raw_response', 'model_capture_bundle']);
    } finally {db.close();}
    assertSavedModelFailure(interrupted);
    for (const phase of ['resume', 'resume-again']) {
      const recovered = interrupted.phase(phase);
      assertSameRun(stopped, recovered);
      assert.equal(recovered.status, 'failed', JSON.stringify(recovered));
      assert.equal(recovered.rows, undefined);
      assertSends(interrupted, ['alpha']);
    }
  });
}

test('public Model local: cancellation finishes a Run when its stopped Model recovery cannot commit', async t => {
  const f = await fixture(t, {immediate: true, combined: true, usageOverflow: true, permitCancellation: true});
  const stopped = f.phase('immediate-crash-saved', {}, 77);
  assert.equal(stopped.boundary, 'infer_model_settlement_committed');
  assertSends(f, ['alpha']);
  let cancelled;
  try { cancelled = f.phase('cancel-recovery-commit-refused', {recoveryRef: stopped.ref}); }
  finally { assertSends(f, ['alpha']); }
  assertSameRun(stopped, cancelled);
  const order = f.lines('recovery-order.jsonl').map(entry => entry.event);
  assert.equal(order[0], 'recovery_commit_refused');
  assert.ok(order.includes('cancellation_returned'));
  assert.equal(cancelled.control.cancellation_requested, true);
  assert.equal(cancelled.status, 'cancelled', JSON.stringify(cancelled));
  assert.equal(cancelled.control.physical_stop, 'confirmed');
  const first = f.lines('recovery-order.jsonl').find(entry => entry.event === 'first_status');
  assert.equal(first.revision, cancelled.control.revision);
  const journal = join(f.root, 'host/state/client.sqlite3');
  const retained = modelJournalSnapshot(journal);
  const cold = f.phase('resume-again', {attachOriginal: true});
  assertSameRun(cancelled, cold);
  assert.equal(cold.status, cancelled.status);
  assert.deepEqual(cold.control, cancelled.control);
  assert.equal(modelJournalSnapshot(journal), retained);
  assertSends(f, ['alpha']);
});

test('public Model local: first CLI attach returns the cancellation revision committed during observation', async t => {
  const f = await fixture(t, {immediate: true, combined: true, usageOverflow: true, permitCancellation: true});
  const stopped = f.phase('immediate-crash-saved', {}, 77);
  assert.equal(stopped.boundary, 'infer_model_settlement_committed');
  const accepted = f.phase('cancel-recovery-commit-refused', {recoveryRef: stopped.ref, deferObservationToCli: true});
  assert.deepEqual(accepted.ref, stopped.ref);
  assert.equal(accepted.cancellation.kind, 'accepted');
  assertSends(f, ['alpha']);

  const journal = join(f.root, 'host/state/client.sqlite3');
  const readHead = () => {
    const db = new DatabaseSync(journal, {readOnly: true});
    try {
      const head = db.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_runs'").get();
      const saved = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'").get();
      return {revision: head.revision, state: JSON.parse(JSON.parse(Buffer.from(saved.body).toString()).run_state_key)};
    } finally { db.close(); }
  };
  const before = accepted.cancellation.cancellation.revision;
  const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
  const {nativeLocalAdoptionRuntimeForTest} = await import(adopter
    ? new URL('./native-local-adoption.mjs', pathToFileURL(adopter)).href
    : '../../scripts/fixtures/native-local-adoption.mjs');
  const runtime = await nativeLocalAdoptionRuntimeForTest(
    await realpath(join(process.cwd(), 'node_modules/@actql/local-node/_build/local-runtime')));
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert.ok(cli);
  const directory = join(f.root, 'host');
  const attach = () => spawnSync(cli, ['--mode', 'local', '--config-root', join(directory, 'source'),
    '--config-file', 'config.json', '--input-root', f.root, 'attach', '--ref-file', 'run.json'], {
    cwd: directory, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, encoding: 'utf8', timeout: 45_000,
  });
  const first = attach();
  assert.ifError(first.error);
  assert.equal(first.status, 0, first.stderr);
  const attached = JSON.parse(first.stdout);
  const {revision, state} = readHead();
  assert.deepEqual(attached.ref, stopped.ref);
  assert.equal(revision, before + 1);
  assert.equal(attached.revision, revision);
  assert.equal(state.control.revision, revision);
  assert.equal(state.status, 'cancelled');
  assert.equal(state.control.cancellation_requested, true);
  assert.equal(state.control.physical_stop, 'confirmed');
  const retained = modelJournalSnapshot(journal);
  const cold = f.phase('resume-again', {attachOriginal: true});
  assert.deepEqual(cold.ref, attached.ref);
  assert.equal(cold.status, state.status);
  assert.deepEqual(cold.control, state.control);
  assert.equal(modelJournalSnapshot(journal), retained);

  // A different Local Account cannot reuse this Run's admitted authority.
  const file = join(directory, 'state', 'account.json');
  const original = readFileSync(file);
  const account = JSON.parse(original);
  const entry = account.entries.find(value => value.entry_id === 'run-read');
  assert.equal(entry.outcome, 'allow');
  entry.outcome = 'deny';
  try {
    writeFileSync(file, JSON.stringify(account));
    const denied = attach();
    assert.ifError(denied.error);
    assert.equal(denied.status, 1);
    assert.equal(denied.stdout, '');
    assert.match(denied.stderr, /LocalCommandPreparationUnavailable:retained-installation:adoption/);
    assert.equal(modelJournalSnapshot(journal), retained);
  } finally { writeFileSync(file, original); }
  assertSends(f, ['alpha']);
});

test('public Model local: a refused stopped settlement fails the same Run without a resend', async t => {
  const f = await fixture(t, {immediate: true, combined: true, count: 3, usageOverflow: true});
  const failed = f.phase('refuse-stopped-settlement');
  assert.equal(failed.status, 'failed');
  assert.ok(f.lines('recovery-order.jsonl').some(({event}) => event === 'stopped_settlement_write_refused'));
  const journal = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
  try {
    const count = namespace => journal.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?')
      .get(namespace).n;
    assert.equal(count('client_model_call_originals'), 1);
    assert.equal(count('client_model_call_settlements'), 0);
  } finally { journal.close(); }
  assertSends(f, ['alpha']);
  const recovered = f.phase('resume');
  assertSameRun(failed, recovered);
  assert.equal(recovered.status, 'failed');
  assertSends(f, ['alpha']);
});

test('public Model local: a lost reply confirms the exact saved failure after recovery', async t => {
  const f = await fixture(t, {immediate: true, combined: true, usageOverflow: true, permitCancellation: true});
  const stopped = f.phase('immediate-crash-saved', {}, 77);
  const recovered = f.phase('cancel-recovery-commit-refused', {recoveryCommitMode: 'lost-after', recoveryRef: stopped.ref});
  assertSameRun(stopped, recovered);
  assert.equal(recovered.status, 'failed');
  assert.equal(recovered.control.cancellation_requested, false);
  assert.equal(recovered.control.physical_stop, 'confirmed');
  assert.equal(recovered.cancellation.kind, 'already_satisfied');
  assert.deepEqual(f.lines('recovery-order.jsonl').map(entry => entry.event),
    ['recovery_commit_reply_lost', 'cancellation_requested', 'cancellation_returned']);
  assertSends(f, ['alpha']);
});

test('public Model local: an unreadable stop recovery keeps cancellation fenced', async t => {
  const f = await fixture(t, {immediate: true, combined: true, usageOverflow: true, permitCancellation: true});
  const stopped = f.phase('immediate-crash-saved', {}, 77);
  const originals = () => {
    const journal = new DatabaseSync(join(f.root, 'host/state/client.sqlite3'), {readOnly: true});
    try {
      const [state] = journal.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_runs'").all();
      assert.equal(JSON.parse(Buffer.from(state.body).toString('utf8')).cancellation_head, null);
      assert.equal(journal.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_cancellations'").get(),
        undefined);
      const entries = journal.prepare(`SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'client_model_call_originals'`).all();
      assert.equal(entries.length, 1);
      return {state, entries};
    } finally { journal.close(); }
  };
  const before = originals();
  const recovered = f.phase('cancel-recovery-commit-refused', {
    recoveryCommitMode: 'unreadable', recoveryRef: stopped.ref,
  });
  assert.deepEqual(recovered.ref, stopped.ref);
  assert.equal(recovered.cancellationRefused, true);
  assert.equal(recovered.statusRefused, true);
  const events = f.lines('recovery-order.jsonl').map(({event}) => event);
  assert.deepEqual(events.slice(0, 2), ['recovery_commit_refused', 'cancellation_requested']);
  assert.ok(events.filter(event => event === 'recovery_read_refused').length >= 2);
  assert.deepEqual(originals(), before);
  assertSends(f, ['alpha']);
});

test('public Model: immediate running cancellation waits for stop and retains the saved response across restart', async t => {
  const f = await fixture(t, {immediate: true, count: 3, permitCancellation: true});
  const cancelled = f.phase('immediate-cancel-saved');
  assert.equal(cancelled.cancellation?.kind, 'accepted');
  assert.equal(cancelled.status, 'cancelled', JSON.stringify(cancelled));
  assertSends(f, ['alpha']);
  assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'Unsent', 'Unsent']);
  const original = readCombinedModelRun(f);
  assert.ok(original.cancellation_head);
  assert.equal(original.checkpoint, null);
  const saved = combinedModelEvidence(f, 0, 'model_slot_capture');
  const replay = f.phase('resume');
  assertSameRun(cancelled, replay);
  assert.equal(replay.status, 'cancelled');
  assert.deepEqual(readCombinedModelRun(f).cancellation_head, original.cancellation_head);
  assert.deepEqual(combinedModelEvidence(f, 0, 'model_slot_capture'), saved);
  assertSends(f, ['alpha']);
});

for (const transport of ['local', 'https']) {
  for (const expiredFirst of [false, true]) {
    const suffix = expiredFirst ? ' after the first approval expires' : '';
    test(`public Model ${transport}: consecutive approvals resume distinct scopes of one combined Run${suffix}`, async t => {
      const f = await fixture(t, {transport, secondModelScope: true, adopted: transport === 'local',
        ...(expiredFirst ? {modelAuthorizationLimits: {checkpoint_ttl_ms: 90_000}} : {})});
      const first = f.phase('wait');
      assertSends(f, []);
      const expiry = Date.parse(first.summary.expiresAt);
      const waiting = f.phase('approve-then-wait', expiredFirst ? {checkpointNowMs: expiry - 30_000} : {});
      assertSameRun(first, waiting);
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.notEqual(waiting.summary.checkpointId, first.summary.checkpointId);
      assertSends(f, ['alpha']);
      const later = expiredFirst ? {checkpointNowMs: expiry + 1} : {};
      if (expiredFirst) {
        assert.ok(Date.parse(waiting.summary.createdAt) < expiry);
        assert.ok(later.checkpointNowMs < Date.parse(waiting.summary.expiresAt));
      }
      const completed = f.phase('approve', later);
      if (expiredFirst) {
        const approval = phase => JSON.parse(phase.resolution.signed[0].approvalEvidenceWire).compatibility_approval;
        const firstApproval = approval(waiting);
        const secondApproval = approval(completed);
        assert.ok(Date.parse(firstApproval.approved_at) < Date.parse(firstApproval.expires_at));
        assert.ok(Date.parse(firstApproval.expires_at) < Date.parse(secondApproval.approved_at));
        assert.ok(Date.parse(secondApproval.approved_at) < Date.parse(secondApproval.expires_at));
      }
      assertSameRun(first, completed);
      assert.equal(completed.status, 'succeeded');
      assert.deepEqual(completed.rows, expectedRows());
      assert.deepEqual(completed.otherRows, [{id: '1', outcome: 'ok', value: {reason: null, risk: 'low'}}]);
      assertSends(f, ['alpha', 'delta']);
      const retained = f.phase('resume', later);
      assert.notEqual(retained.pid, completed.pid);
      assertSameRun(first, retained);
      assert.equal(retained.status, 'succeeded');
      assert.deepEqual(retained.rows, completed.rows);
      assert.deepEqual(retained.otherRows, completed.otherRows);
      assertSends(f, ['alpha', 'delta']);
    });
  }
}

test('public Model: immediate Allow still runs two distinct scopes in the combined Host', async t => {
  const f = await fixture(t, {secondModelScope: true, immediate: true, adopted: true});
  const completed = f.phase('resume');
  assert.equal(completed.status, 'succeeded');
  assert.deepEqual(completed.rows, expectedRows());
  assert.deepEqual(completed.otherRows, [{id: '1', outcome: 'ok', value: {reason: null, risk: 'low'}}]);
  assertSends(f, ['alpha', 'delta']);
});

test('public Model: a long authored unit retains the installed Checkpoint limits', async t => {
  const modelUnitId = 'x'.repeat(65_000);
  const f = await fixture(t, {modelUnitId, adopted: true});
  const waiting = f.phase('wait');
  assert.equal(waiting.status, 'waiting_checkpoint');
  assertSends(f, []);
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const {body} = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
    const row = JSON.parse(Buffer.from(body));
    const checkpoint = JSON.parse(JSON.parse(row.checkpoint).checkpoint);
    assert.equal(checkpoint.subject.unit_id, modelUnitId);
  } finally {database.close();}
  const reopened = f.phase('wait');
  assertSameRun(waiting, reopened);
  assert.deepEqual(reopened.summary, waiting.summary);
  assert.deepEqual(reopened.review, waiting.review);
  assertSends(f, []);
});

test('public Model local: refuses an admitted submission after Allow changes to Delegate', async t => {
  const f = await fixture(t);
  const refused = f.phase('preparation-switch-to-delegate');
  assert.deepEqual(refused.refusals, ['ClientHostFailure', 'ClientHostFailure']);
  const database = new DatabaseSync(join(f.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const intent = database.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_submitted_intents'");
    const before = intent.all();
    assert.equal(before.length, 1);
    const notStarted = () => {
      assert.deepEqual(savedModelOriginalRows(f), []);
      assert.equal(database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_model_call_settlements'").get().n, 0);
      assertSends(f, []);
    };
    notStarted();
    const file = join(f.root, 'host', 'state', 'account.json');
    const bytes = readFileSync(file);
    const account = JSON.parse(bytes);
    const write = account.entries.find(entry => entry.entry_id === 'compute-write');
    assert.equal(write.outcome, 'allow');
    write.outcome = 'delegate';
    try {
      writeFileSync(file, JSON.stringify(account));
      const denied = f.phase('preparation-switched-cold', {}, 1, 'LocalHostOpeningUnavailable');
      assert.ok(!denied.observations.some(event => event.name === 'physical_start_reserved'));
      notStarted();
    } finally {
      writeFileSync(file, bytes);
    }
    const restored = f.phase('preparation-switched-cold');
    assert.equal(restored.kind, 'preparing');
    assert.ok(!restored.observations.some(event => event.name === 'physical_start_reserved'));
    assert.deepEqual(intent.all(), before);
    notStarted();
  } finally {database.close();}
});

test('public Model: cancellation cannot take over an unexpired Model resume lease', async t => {
  const f = await fixture(t, {count: 3, permitCancellation: true});
  const waiting = f.phase('wait');
  f.phase('approve-crash-unknown', {}, 77);
  const former = combinedWaitingClosure(f, waiting.ref).resumeIntent;
  assert.ok(former);
  assert.ok(Date.now() < Number(JSON.parse(former).lease_expires_ms));
  const cancelled = f.phase('cancel-unknown-during-lease');
  assertSameRun(waiting, cancelled);
  assert.equal(cancelled.status, 'resuming');
  assert.equal(cancelled.control.cancellation_requested, true);
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref).resumeIntent, former);
  assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
  assertSends(f, ['alpha', 'bravo']);
});

test('public Model: exactly one expired Model cancellation takeover can record reconciliation', async t => {
  const f = await fixture(t, {count: 3, permitCancellation: true});
  const waiting = f.phase('wait');
  f.phase('approve-crash-unknown', {}, 77);
  const former = JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent);
  assert.match(former.generation, /^\d+$/u);
  assert.ok(Date.now() < Number(former.lease_expires_ms));
  const accepted = f.phase('cancel-unknown-during-lease');
  assertSameRun(waiting, accepted);
  assert.equal(accepted.status, 'resuming');
  assert.equal(accepted.control.cancellation_requested, true);
  assert.deepEqual(JSON.parse(combinedWaitingClosure(f, waiting.ref).resumeIntent), former);
  await pause(Math.max(0, Number(former.lease_expires_ms) - Date.now()) + 50);
  const cancelled = f.phase('resume-cancelled-contended', {previousGeneration: former.generation});
  assertSameRun(waiting, cancelled);
  assert.equal(cancelled.status, 'needs_reconciliation');
  assert.equal(f.read('contending-process.json').status, 0);
  const observer = f.read('contending-open-result.json');
  assertSameRun(waiting, observer);
  assert.equal(observer.status, 'resuming');
  assert.equal(observer.calls, 2);
  const claim = f.read('takeover-claim.json');
  const written = combinedWaitingClosure(f, waiting.ref);
  const resumed = JSON.parse(written.resumeIntent);
  assert.equal(BigInt(resumed.generation), BigInt(former.generation) + 1n);
  assert.notEqual(resumed.claimant, former.claimant);
  assert.equal(resumed.claimant, claim.claimant);
  assert.equal(resumed.generation, claim.generation);
  assert.deepEqual(combinedModelCalls(f, 3), ['SavedSuccess', 'EnteredUnknown', 'Unsent']);
  const cold = f.phase('resume');
  assertSameRun(waiting, cold);
  assert.equal(cold.status, 'needs_reconciliation');
  assert.deepEqual(combinedWaitingClosure(f, waiting.ref), written);
  assertSends(f, ['alpha', 'bravo']);
});
