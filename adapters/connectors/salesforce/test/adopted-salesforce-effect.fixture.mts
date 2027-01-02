import assert from 'node:assert/strict';
import {execFile, execFileSync, fork, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {constants, writeFileSync} from 'node:fs';
import {copyFile, mkdir, mkdtemp, readFile, readdir, rename, rm, stat, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {delimiter, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {mock, type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {HostDecider, HostDecisionView} from '@actql/local-node';
import type {WireLogicalStep, WireRunExecutionAttempt} from '@actql/client-wire';
import {connect, type RunReference} from '@actql/node';
import {explainEffectUncertainty, formatEffectUncertainty, getSubmissionOutcome,
  signCheckpointAnswer, type RunState, type SignedCheckpointAnswer,
  type SubmissionReference} from '@actql/sdk';
import {committedEffectApprovalExit, damageRetainedEffectResult, readCommittedEffectReceipts,
  readModelApprovalSourceReservations,
  stopAfterCommittedEffectApproval}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {readCommittedRunSourceEvidence} from '../../../../scripts/fixtures/two-source-public-query.mjs';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import {assertNoLegacyModelDatabases}
  from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {assertProjectCsvSourcesHaveNoBodies}
  from '../../../../scripts/fixtures/committed-model-settlement.fixture.mjs';
import {generatedProjectCsvRows} from '../../../../scripts/fixtures/project-csv-binding-data.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {withoutObservationClock} from '../../../../scripts/fixtures/run-revision-assertions.mjs';
import {submittedReferenceId} from '../../../host-node/fixtures/submitted-request-id.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import {readComputeEffectProgram, storedRecords, fourRecords, expectedBodies, expectedUpdates, expectedOrgAfterSuccess,
  multiSelectSalesforceUpdateProgram, temporalSalesforceUpdateFields, temporalSalesforceUpdateProgram,
  typedSalesforceUpdateFields, typedSalesforceUpdateProgram}
  from './read-compute-effect.program.fixture.mjs';
import {salesforceLocalPackage} from './adopted-salesforce-source.fixture.mjs';
import {numberText, temporalValues, typedSalesforceUpdateRecords} from './salesforce-effect-site.fixture.mjs';
import {effectProgram, holdAdoptedSalesforceUpdate, installAdoptedSalesforceUpdate, openUpdateClient, openUpdateHost,
  principal, resource, salesforceUpdateSigner, salesforceValuesUpdateDocument, terminalStates, token,
  type Transport, type UpdateHost, type UpdateOptions}
  from './adopted-salesforce-update.fixture.mjs';

type UpdateClient = Awaited<ReturnType<typeof connect>>;
type UpdateRun = Awaited<ReturnType<UpdateClient['attach']>>;

async function effectComputeAttempts(run: UpdateRun,
    origin: 'source' | 'values' = 'source'): Promise<readonly WireRunExecutionAttempt[]> {
  const explanation = await run.explain();
  assert.deepEqual(explanation.run_ref, run.ref);
  const {execution_attempts: attempts, plan_view: plan} = explanation;
  assert(attempts);
  assert(plan);
  const stages = origin === 'source'
    ? [{operators: ['filter', 'select'], registration: 'salesforce'},
      {operators: ['derive', 'select'], registration: 'local'}]
    : [{operators: ['values'], registration: 'local'}];
  const remainingSteps = new Map<string, string>();
  for (const [stage, {operators, registration}] of stages.entries()) {
    const steps: readonly WireLogicalStep[] = plan.logical_map.steps.filter(step =>
      step.key.stage_ordinal === stage && step.key.occurrence.kind === 'operation');
    assert.deepEqual(steps.map(step => step.operator), operators);
    for (const step of steps) {
      assert(!remainingSteps.has(step.step_id), 'the checked plan repeats an operation');
      remainingSteps.set(step.step_id, registration);
    }
  }

  const tasks = new Set<number>();
  for (const attempt of attempts) {
    assert(!tasks.has(attempt.task), 'a checked Task was recorded more than once');
    tasks.add(attempt.task);
    assert.equal(attempt.attempt, 1);
    assert.equal(attempt.site, 'local');
    const [firstStep] = attempt.logical_step_ids;
    assert(firstStep);
    const registration = remainingSteps.get(firstStep);
    assert(registration, 'the attempt has no outstanding checked operation');
    assert.deepEqual(attempt.candidates.filter(candidate => candidate.state === 'selected'),
      [{registration, state: 'selected'}]);
    for (const step of attempt.logical_step_ids) {
      assert.equal(remainingSteps.get(step), registration,
        'the attempt repeats an operation or records a step of another provider');
      remainingSteps.delete(step);
    }
  }
  assert.deepEqual([...remainingSteps.keys()], [], 'all checked operations have one execution attempt');
  return attempts;
}

async function capturedPayloadFiles(directory: string) {
  const results = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
  const entries = await readdir(results).catch((error: NodeJS.ErrnoException) => {
    if (error.code === 'ENOENT') return [];
    throw error;
  });
  return entries.filter(name => name.startsWith('payload-') || name.startsWith('alloc-')).sort();
}

async function heldEffectComputeAttempts(fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>,
    transport: Transport, origin: 'source' | 'values' = 'source') {
  const {client, close} = await fixture.open(transport);
  try {
    return await effectComputeAttempts(await client.attach(fixture.run.ref), origin);
  } finally {
    await close();
  }
}

async function updateCheckpoint(client: UpdateClient, checkpointId: string, checkpointCid: string) {
  const {items} = await client.checkpoints({checkpointId: checkpointId});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint?.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, checkpointCid);
  assert.equal(checkpoint.phase, 'commit');
  return checkpoint;
}

async function originalUpdateReview(client: UpdateClient, waiting: RunState) {
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.ok(waiting.checkpoint);
  const {checkpoint_id, checkpoint_cid} = waiting.checkpoint;
  const summary = await updateCheckpoint(client, checkpoint_id, checkpoint_cid);
  const review = await client.reviewCheckpoint(summary);
  const projection = JSON.parse(new TextDecoder().decode(review.bytes));
  assert.equal(review.checkpointCid, checkpoint_cid);
  assert.equal(review.artifactCid, summary.reviewProjectionCid);
  assert.equal(projection.review_projection_cid, summary.reviewProjectionCid);
  assert.equal(projection.effect_preview_cid, summary.requiredArtifact.cid);
  return Buffer.from(review.bytes).toString('base64');
}

function stopAtCaptureCommit(directory: string, at: CaptureStop) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    if (sql === 'COMMIT' && this.location('main') === journal &&
        this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'effect_capture_custody'").get() !== undefined) {
      if (at === 'after-capture-commit') execute.call(this, sql);
      process.exit(committedEffectApprovalExit);
    }
    return execute.call(this, sql);
  };
}

type ResponseStop = 'dispatching' | 'raw-response' | 'typed-receipt';
type ExpectedSavedResponse = 204 | 400 | Readonly<{status: 200 | 201; body: string}>;
type CaptureStop = 'before-capture-commit' | 'after-capture-commit';

type UpdateCut = {host: UpdateHost} & (
  {at: 'approval'; ref: RunReference} |
  {at: 'dispatching'; ref: RunReference; mark: string; dispatchOrdinal?: 1 | 2} |
  {at: Exclude<ResponseStop, 'dispatching'>; ref: RunReference; mark: string; response?: ExpectedSavedResponse} |
  {at: CaptureStop}
);
type UpdateReceiptCut = Extract<UpdateCut, {at: ResponseStop}>;

async function withStoppedUpdateHost<T>(input: UpdateCut, use: (client: UpdateClient) => Promise<T>) {
  const child = fork(fileURLToPath(import.meta.url), ['stop-at-update-commit']);
  const closed = once(child, 'close');
  let client: UpdateClient | undefined;
  try {
    const listening = Promise.race([
      once(child, 'message').then(([message]) => message as {endpoint: string}),
      closed.then(exit => {throw new Error(`Salesforce Host stopped before listening: ${exit}`);}),
    ]);
    child.send(input);
    const {endpoint} = await listening;
    client = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
    const result = await use(client);
    assert.deepEqual(await closed, [committedEffectApprovalExit, null]);
    return result;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
    await client?.close();
  }
}

async function stopAtUpdateReceipt(transport: Transport, input: UpdateReceiptCut) {
  if (transport === 'https') {
    await withStoppedUpdateHost(input, async client => {
      const original = await client.attach(input.ref);
      assert.deepEqual(original.ref, input.ref);
      await assert.rejects(original.reconcile());
    });
    return;
  }
  const child = fork(fileURLToPath(import.meta.url), ['stop-at-local-update-receipt']);
  const closed = once(child, 'close');
  try {
    child.send(input);
    assert.deepEqual(await closed, [committedEffectApprovalExit, null]);
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
  }
}

async function stopAfterApproval(fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>) {
  const {hostInput, run, held, signer, writes} = fixture;
  const original = held.checkpoint;
  assert.ok(original);
  const signed = await withStoppedUpdateHost({host: hostInput, ref: run.ref, at: 'approval'}, async client => {
    const attached = await client.attach(run.ref);
    const waiting = await attached.status();
    assert.equal(waiting.run_id, held.run_id);
    assert.deepEqual(waiting.checkpoint, original);
    const checkpoint = await updateCheckpoint(client, original.checkpoint_id, original.checkpoint_cid);
    // The child loses the reply after COMMIT, before the Run claims dispatch.
    let request: Parameters<UpdateClient['resolveCheckpoints']>[0] | undefined;
    await assert.rejects(client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}), error => {
      const reply = error as {code?: string; cause?: {code?: string};
        signed?: Parameters<UpdateClient['resolveCheckpoints']>[0]};
      assert.equal(reply.code, 'ResolutionUnknown');
      assert.ok(reply.signed);
      // An HTTP error can also leave the resolution unknown. It did not
      // disconnect at COMMIT, so let the owner close the still-live child.
      assert.equal(reply.cause?.code, 'ClientTransportUnknown');
      request = reply.signed;
      return true;
    });
    assert.ok(request);
    return request;
  });
  assert.deepEqual(writes(), []);
  return signed;
}

function holdTwoSalesforceWrites(t: TestContext, kind: 'create' | 'upsert', nonce: string,
    transport: Transport, response?: {status: 200 | 201; raw: string}) {
  const creating = kind === 'create';
  const ids = creating ? ['a00000000000001', 'a00000000000002'] : ['..', 'a/b'];
  return holdAdoptedSalesforceUpdate(t, nonce, {
    create: creating, upsert: !creating, initialTransport: transport, valuesIds: ids,
    valuesProgram: mapping => {
      const selected = {target: `connector://crm-main/${resource}`, mapping, from: {result: 'rows'}};
      const write = creating ? selected : {...selected, key: 'id', set: {Name: {field: 'id'}}};
      return JSON.stringify(effectProgram({save: {[kind]: write}}, ids.map(id => ({id}))));
    },
    sourceProvider: {
      ...(response === undefined ? {} : {writeReplies: {1: {...response, applied: true}}}),
      ...(creating ? {} : {storedRecords: [{Id: 'a00000000000001', External_Key__c: ids[0], Name: 'before'}]}),
    },
  });
}

function claimedUpdateLeaseExpiry(database: DatabaseSync, runDefinitionCid: string) {
  const original = database.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(runDefinitionCid);
  if (typeof original?.wire !== 'string') return undefined;
  const {checkpoint} = JSON.parse(original.wire);
  if (typeof checkpoint !== 'string') return undefined;
  const {resume_intent: intent} = JSON.parse(checkpoint);
  if (typeof intent !== 'string') return undefined;
  const resume = JSON.parse(intent);
  if (resume.state !== 'claimed') return undefined;
  const expiry = Number(resume.lease_expires_ms);
  assert.ok(Number.isSafeInteger(expiry));
  return expiry;
}

// Select the physical crash at the original COMMIT. Outside this hook the
// client verifies recovery and the provider's requests through public calls.
function stopAfterFirstResponse(input: UpdateReceiptCut) {
  const {host, ref, at, mark} = input;
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(host.directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    if (at === 'dispatching') {
      const ordinal = input.dispatchOrdinal ?? 1;
      const dispatching = this.prepare(`SELECT COUNT(*) AS count FROM actql_records AS entry JOIN actql_records AS run
        ON run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
        WHERE entry.namespace = 'client_effect_ledger_entries' AND run.namespace = 'client_runs'
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
        AND json_extract(CAST(entry.body AS TEXT), '$.state') = 'dispatching'`).get(ref.runDefinitionCid);
      if (dispatching?.count !== ordinal) return result;
      const receipts = this.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_effect_row_receipt'").get();
      assert.equal(receipts?.count, ordinal - 1);
    } else {
      const expected = input.response ?? 204;
      const rows = (namespace: string) => this.prepare('SELECT body FROM actql_records WHERE namespace = ?').all(namespace);
      const selected = at === 'typed-receipt' ? 'client_effect_row_receipt' : 'client_effect_response_meta';
      if (rows(selected).length === 0) return result;
      const metadata = rows('client_effect_response_meta');
      const raw = rows('client_effect_response_bytes');
      assert.equal(metadata.length, 1);
      assert.equal(raw.length, 1);
      const status = typeof expected === 'number' ? expected : expected.status;
      assert.equal(Buffer.from(metadata[0]!.body as Uint8Array).toString('utf8').split('\n')[1], String(status));
      const body = Buffer.from(raw[0]!.body as Uint8Array);
      if (typeof expected === 'object') assert.deepEqual(body, Buffer.from(expected.body, 'utf8'));
      else if (expected === 204) assert.equal(body.byteLength, 0);
      else assert.equal(JSON.parse(body.toString('utf8'))[0].errorCode, 'INVALID_FIELD');
      assert.equal(rows('client_effect_row_receipt').length, at === 'typed-receipt' ? 1 : 0);
    }
    const expiry = claimedUpdateLeaseExpiry(this, ref.runDefinitionCid);
    assert.ok(expiry !== undefined && expiry > Date.now());
    writeFileSync(mark, String(expiry), {flag: 'wx', mode: 0o600});
    process.exit(committedEffectApprovalExit);
  };
}

function readSourceJournal<T>(directory: string, read: (database: DatabaseSync) => T): T {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {return read(database);} finally {database.close();}
}

function sourceGrantUses(directory: string) {
  return readSourceJournal(directory, database => database.prepare(`
    WITH grants(cid) AS (
      SELECT json_extract(CAST(body AS TEXT), '$[2]') FROM actql_records
      WHERE namespace = 'credential-source-read-grants-v1'
    )
    SELECT g.cid, c.claim_key, c.ordinal, o.record_key AS outcome
    FROM grants g
    JOIN actql_claims c ON c.namespace = 'native-credential-use:' || g.cid
    JOIN actql_records u ON u.namespace = c.namespace AND u.record_key = c.claim_key
    LEFT JOIN actql_records o ON o.namespace = 'native-credential-outcome:' || g.cid AND o.record_key = c.claim_key
  `).all());
}

async function installSourceGrantFixture(t: TestContext, options: UpdateOptions) {
  const uses: ReturnType<typeof sourceGrantUses> = [];
  const targetUses: ReturnType<typeof sourceGrantUses>[] = [];
  let observing = true;
  const fixture = await installAdoptedSalesforceUpdate(t, {...options, withSource: true,
    sourceProvider: {...options.sourceProvider, onQueryRequest() {
      // Observe the actual signed grants before the provider returns the query.
      uses.push(...sourceGrantUses(fixture.directory));
      options.sourceProvider?.onQueryRequest?.();
    }, onTargetRead(id) {
      // The later signed application has its own credential owner.
      if (observing) targetUses.push(sourceGrantUses(fixture.directory).filter(use => use.outcome === null));
      return options.sourceProvider?.onTargetRead?.(id);
    }}});
  return {...fixture, assertReturnedSourceGrantsRetired() {
    observing = false;
    assert.ok(uses.some(use => use.outcome === null), 'the query used a signed grant before receiving its reply');
    for (const records of targetUses) assert.ok(records.length, 'the preview read used a signed grant');
    readSourceJournal(fixture.directory, database => {
      const row = database.prepare(`SELECT count(*) AS count FROM actql_records
        WHERE namespace = 'credential-source-read-grants-v1'`).get();
      assert.equal(row?.count, 0, 'the returned Source keeps no active grant row');
      const claim = database.prepare('SELECT ordinal FROM actql_claims WHERE namespace = ? AND claim_key = ?');
      const records = database.prepare('SELECT count(*) AS count FROM actql_records WHERE namespace IN (?, ?)');
      for (const {cid, claim_key, ordinal} of [...uses, ...targetUses.flat()]) {
        const namespace = `native-credential-use:${cid}`;
        assert.equal(claim.get(namespace, claim_key)?.ordinal, ordinal, 'the consumed use remains fenced');
        assert.equal(records.get(namespace, `native-credential-outcome:${cid}`)?.count, 0,
          'confirmed use and outcome records are retired with the grant');
      }
    });
  }};
}

type ColdUpdate = Readonly<{host: UpdateHost; ref: RunReference; expectedRunId: string;
  transport: Transport; physicalStop?: 'confirmed' | 'unknown';
  executionAttempts?: readonly WireRunExecutionAttempt[]} & (
  {status: 'succeeded'; rows: readonly Record<string, unknown>[]; result?: 'answer' | 'updates'; resumedAt?: number} |
  {status: 'waiting_checkpoint'; held: RunState; review: string} |
  {status: 'cancelled'; result: 'answer' | 'updates'} |
  {status: 'needs_reconciliation'; result?: 'answer' | 'updates';
    unresolvedEffect?: {submissionRef: SubmissionReference; recordedState: RunState; effectNames: readonly string[]}} |
  {status: 'needs_reconciliation'; result: 'updates'; submissionRef: SubmissionReference; document: string;
    recordedState: RunState; observation: RunState} |
  {status: 'failed'; result: 'answer' | 'updates'; code: string | undefined;
    terminalError?: RunState['terminal_error'];
    unrelated?: {ref: RunReference; runId: string; rows: readonly Record<string, unknown>[]}}
)>;

async function verifyColdUpdate(input: ColdUpdate) {
  const options = 'unresolvedEffect' in input && input.unresolvedEffect !== undefined
    ? {timeout: 30_000} : undefined;
  const child = fork(fileURLToPath(import.meta.url), ['read-committed-source-update'], options);
  const closed = once(child, 'close');
  child.send(input);
  assert.deepEqual(await closed, [0, null]);
  assert.ok(Number.isSafeInteger(child.pid));
  return child.pid;
}

function verifyUnresolvedEffectPresentation(
  ref: RunReference, state: RunState, reconciled: RunState, effectNames: readonly string[],
) {
  assert.equal(state.status, 'needs_reconciliation');
  assert.deepEqual(state.next_action, {kind: 'reconcile', effects: effectNames});
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  const explanation = {observation: 'effect_outcome_unknown',
    summary: 'External Effect outcomes are unknown. Computation stop does not establish their outcome or resource release.',
    effects: effectNames, physicalStop: 'confirmed', controlRevision: state.control?.revision,
    next: {operation: 'reconcile', ref}};
  assert.deepEqual(explainEffectUncertainty(state), explanation, '[check-mutation:effect-explanation]');
  assert.deepEqual(explainEffectUncertainty(state, {locale: 'ja'}), {...explanation,
    summary: '外部Effectの結果は未確定です。計算の停止はEffectの結果や資源解放を示しません。'},
  '[check-mutation:operation-effect-public-locale]');
  assert.equal(explainEffectUncertainty({...state}), undefined);
  for (const format of ['text', 'html', 'json'] as const) {
    const output = formatEffectUncertainty(state, {format});
    assert.ok(output);
    if (format === 'json') {
      assert.deepEqual(JSON.parse(output).explanation, explanation, '[check-mutation:operation-effect-public-format]');
    }
  }
  assert.deepEqual(reconciled, state, '[check-mutation:effect-reconciliation-state]');
  assert.deepEqual(explainEffectUncertainty(reconciled), explanation, '[check-mutation:effect-reconciliation-explanation]');
}

type HeldLocalUpdate = {ref: RunReference; submissionRef: SubmissionReference; held: RunState};
type LocalUpdateStep = {host: UpdateHost} & (
  {kind: 'submit'; document: string; reportTerminal?: boolean} |
  {kind: 'approve'; original: HeldLocalUpdate} |
  {kind: 'resume' | 'replay-read'; original: HeldLocalUpdate; answer: SignedCheckpointAnswer}
);
type CompletedLocalUpdate = {kind: 'resume'; state: RunState; rows: readonly unknown[];
  pid: number; startedAt: number; finishedAt: number};

type LocalUpdateStepReply = ({kind: 'submit'} & HeldLocalUpdate) |
  {kind: 'approve'; answer: SignedCheckpointAnswer} |
  {kind: 'replay-read'; state: RunState; pid: number} |
  CompletedLocalUpdate;

function assertReobservedLocalUpdate(first: CompletedLocalUpdate, replay: LocalUpdateStepReply) {
  assert.equal(replay.kind, 'resume');
  const [previous, current] = [first, replay].map(({state, pid, startedAt, finishedAt, ...reply}) =>
    ({pid, reply, ...withoutObservationClock(state, startedAt, finishedAt, ['answer'])}));
  assert.notEqual(current.pid, previous.pid);
  assert.ok(current.timestamp > previous.timestamp);
  assert.deepEqual({reply: current.reply, state: current.facts}, {reply: previous.reply, state: previous.facts});
}

async function runLocalUpdateStep(input: LocalUpdateStep): Promise<LocalUpdateStepReply> {
  const child = fork(fileURLToPath(import.meta.url), ['local-update-restart-step']);
  const exited = once(child, 'close');
  try {
    const received = Promise.race([
      once(child, 'message', {signal: AbortSignal.timeout(45_000)}).then(([message]) => message as LocalUpdateStepReply),
      exited.then(exit => {throw new Error(`Local Salesforce ${input.kind} stopped before its reply: ${exit}`);}),
    ]);
    child.send(input);
    const reply = await received;
    assert.equal(reply.kind, input.kind);
    assert.deepEqual(await exited, [input.kind === 'approve' ? committedEffectApprovalExit : 0, null]);
    return reply;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await exited;
  }
}

async function runLocalUpdateRestartChild(input: LocalUpdateStep) {
  setDefaultCACertificates([...getCACertificates('default'), input.host.ca]);
  const {client, close} = await openUpdateClient(input.host, 'local');
  let reply: LocalUpdateStepReply;
  try {
    if (input.kind === 'submit') {
      const submissionRef = client.newSubmission({nonce: 'update-local-once'});
      const run = await client.run(input.document, {format: 'json', submissionRef});
      const held = await run.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(held.status, 'waiting_checkpoint', input.reportTerminal ? JSON.stringify({
        status: held.status,
        terminalCode: held.terminal_error?.code,
        physicalStop: held.control?.physical_stop,
        resultAvailable: held.result_available,
      }) : undefined);
      assert.ok(held.checkpoint);
      reply = {kind: 'submit', ref: run.ref, submissionRef, held};
    } else {
      const {ref, submissionRef, held} = input.original;
      const found = await client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.submissionRef, submissionRef);
      assert.deepEqual(found.admission.ref, ref);
      const run = await client.attach(ref);
      assert.deepEqual(run.ref, ref);
      if (input.kind === 'approve') {
        const waiting = await run.status();
        assert.equal(waiting.run_id, held.run_id);
        assert.deepEqual(waiting.checkpoint, held.checkpoint);
        assert.ok(waiting.checkpoint);
        const checkpoint = await updateCheckpoint(client, waiting.checkpoint.checkpoint_id, waiting.checkpoint.checkpoint_cid);
        const signer = await salesforceUpdateSigner(input.host.directory, ref.authorityScopeCid);
        const answer = await signCheckpointAnswer(checkpoint, 'approved', signer);
        // The next process replays this exact answer to verify the durable approval.
        await new Promise<void>((resolve, reject) => process.send!({kind: 'approve', answer},
          error => error ? reject(error) : resolve()));
        stopAfterCommittedEffectApproval(input.host.directory, ref.runDefinitionCid);
        await client.resolveCheckpoints([answer]);
        assert.fail('Local Salesforce approval did not stop at its original COMMIT');
      }
      const duplicate = await client.resolveCheckpoints([input.answer]);
      assert.deepEqual(duplicate.results.map(result => result.status), ['duplicate']);
      if (input.kind === 'replay-read') {
        reply = {kind: input.kind, state: await run.status(), pid: process.pid};
      } else {
        const startedAt = Date.now();
        const state = await run.reconcile({signal: AbortSignal.timeout(12_000)});
        const finishedAt = Date.now();
        assert.equal(state.status, 'succeeded');
        assert.equal(state.run_id, held.run_id);
        reply = {kind: 'resume', state, rows: await run.result('answer').all(),
          pid: process.pid, startedAt, finishedAt};
      }
    }
  } finally {await close();}
  process.send!(reply);
  process.disconnect();
}

if (process.argv[2] === 'read-committed-source-update') {
  const [input] = await once(process, 'message') as [ColdUpdate];
  // A lease-expiry simulation advances the Store clock across the restart.
  // The fresh process must see at least the instant of the resumed write.
  if (input.status === 'succeeded' && input.resumedAt !== undefined && input.resumedAt > Date.now()) {
    mock.timers.enable({apis: ['Date'], now: input.resumedAt});
  }
  const {host, ref, expectedRunId, transport} = input;
  setDefaultCACertificates([...getCACertificates('default'), host.ca]);
  const {client, close} = await openUpdateClient(host, transport);
  try {
    const run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const state = await run.status();
    assert.equal(state.run_id, expectedRunId);
    assert.equal(state.status, input.status);
    if (input.physicalStop) assert.equal(state.control?.physical_stop, input.physicalStop);
    if (input.executionAttempts !== undefined) {
      assert.deepEqual((await run.explain()).execution_attempts, input.executionAttempts);
    }
    if (input.status === 'succeeded') {
      assert.deepEqual(await run.result(input.result ?? 'updates').all(), input.rows);
    } else if (input.status === 'waiting_checkpoint') {
      assert.deepEqual(state, input.held);
      assert.equal(await originalUpdateReview(client, state), input.review);
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      if ('observation' in input) {
        const found = await client.lookupSubmission(input.submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.submissionRef, input.submissionRef);
        assert.deepEqual(found.admission.ref, ref);
        const replay = await client.run(input.document, {format: 'json', submissionRef: input.submissionRef});
        assert.deepEqual(replay.ref, ref);
        assert.deepEqual(await replay.status(), input.recordedState);
        assert.deepEqual(state, input.recordedState);
        assert.deepEqual((await client.checkpoints()).items, []);
      }
      if (input.status === 'failed') {
        assert.equal(state.terminal_error?.code, input.code);
        if (input.terminalError !== undefined) assert.deepEqual(state.terminal_error, input.terminalError);
        if (input.unrelated !== undefined) {
          const {ref, runId, rows} = input.unrelated;
          const unrelated = await client.attach(ref);
          assert.deepEqual(unrelated.ref, ref);
          const published = await unrelated.status();
          assert.equal(published.run_id, runId);
          assert.equal(published.status, 'succeeded');
          assert.deepEqual(await unrelated.result('answer').all(), rows);
        }
      }
      if ('unresolvedEffect' in input && input.unresolvedEffect !== undefined) {
        const {submissionRef, recordedState, effectNames} = input.unresolvedEffect;
        const found = await client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.submissionRef, submissionRef);
        assert.deepEqual(found.admission.ref, ref);
        assert.deepEqual(state, recordedState, '[check-mutation:effect-restart]');
        const reconciled = await run.reconcile();
        verifyUnresolvedEffectPresentation(ref, state, reconciled, effectNames);
        assert.deepEqual(await run.status(), state);
      } else {
        assert.deepEqual(await run.reconcile(), 'observation' in input ? input.observation : state);
      }
      if ('observation' in input) {
        assert.deepEqual(await run.status(), input.recordedState);
        assert.deepEqual((await run.explain()).execution_attempts, input.executionAttempts);
      }
      await assert.rejects(run.result(input.result ?? 'updates').all(),
        {code: 'ResultUnavailable', rowsYielded: 0});
    }
  } finally {await close();}
} else if (process.argv[2] === 'local-update-restart-step') {
  const [input] = await once(process, 'message') as [LocalUpdateStep];
  await runLocalUpdateRestartChild(input);
} else if (process.argv[2] === 'stop-at-local-update-receipt') {
  const [input] = await once(process, 'message') as [UpdateReceiptCut];
  const {host, ref, at} = input;
  setDefaultCACertificates([...getCACertificates('default'), host.ca]);
  const {client, close} = await openUpdateClient(host, 'local');
  try {
    const original = await client.attach(ref);
    assert.deepEqual(original.ref, ref);
    stopAfterFirstResponse(input);
    await original.reconcile({signal: AbortSignal.timeout(12_000)});
    assert.fail(`Local Salesforce did not stop at the ${at} COMMIT`);
  } finally {await close();}
} else if (process.argv[2] === 'approve-local-update-with-lost-reply') {
  const [input] = await once(process, 'message') as [{host: UpdateHost; ref: RunReference; answer: SignedCheckpointAnswer}];
  setDefaultCACertificates([...getCACertificates('default'), input.host.ca]);
  const local = await openUpdateClient(input.host, 'local');
  let dispositions: readonly string[];
  try {
    const run = await local.client.attach(input.ref);
    assert.deepEqual(run.ref, input.ref);
    const resolution = await local.client.resolveCheckpoints([input.answer]);
    dispositions = resolution.results.map(result => result.status);
    const state = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.control?.physical_stop, 'confirmed');
  } finally {await local.close();}
  process.send!(dispositions);
  process.disconnect();
} else if (process.argv[2] === 'stop-at-update-commit') {
  const [input] = await once(process, 'message') as [UpdateCut];
  const {host, at} = input;
  const listening = await openUpdateHost(host);
  if (!('ref' in input)) stopAtCaptureCommit(host.directory, input.at);
  else if (input.at === 'approval') stopAfterCommittedEffectApproval(host.directory, input.ref.runDefinitionCid);
  else stopAfterFirstResponse(input);
  process.send!({endpoint: listening.endpoint});
  await once(process, 'disconnect');
  throw new Error(`The Salesforce Host did not stop at the ${at} COMMIT`);
}

async function stageSalesforceCliCredential(directory: string, profilePaths: readonly string[]) {
  const sites = await Promise.all(profilePaths.map(async path => JSON.parse(await readFile(path, 'utf8')) as {
    cliAlias: string; cliUsername: string; orgId: string; apiOrigin: string;
  }));
  const bin = join(directory, 'fixture-bin');
  const trace = join(directory, 'fixture-command-trace');
  await mkdir(bin);
  const displays = sites.map(site => ({
    args: ['org', 'display', '--target-org', site.cliAlias, '--json'],
    connection: {alias: site.cliAlias, username: site.cliUsername, id: site.orgId, instanceUrl: site.apiOrigin},
  }));
  const tokens = [...new Set(sites.map(site => site.cliUsername))]
    .map(name => ['org', 'auth', 'show-access-token', '--target-org', name, '--json']);
  const credentialCommand = join(bin, 'sf');
  await writeFile(credentialCommand, `#!/usr/bin/env node
const {appendFileSync} = require('node:fs');
const displays = ${JSON.stringify(displays)};
const tokens = ${JSON.stringify(tokens)};
const trace = ${JSON.stringify(trace)};
const record = event => appendFileSync(trace, event + String.fromCharCode(10));
record('started');
const supplied = JSON.stringify(process.argv.slice(2));
const display = displays.find(item => JSON.stringify(item.args) === supplied);
const token = tokens.some(args => JSON.stringify(args) === supplied);
if (!display && !token) {
  record('unexpected_arguments');
  process.exit(1);
}
record(display ? 'display' : 'token');
const result = display ? display.connection : {accessToken: 'test-only-secret'};
console.log(JSON.stringify({status: 0, result}));
`, {mode: 0o700});
  await promisify(execFile)(process.execPath, ['--check', credentialCommand]);

  return {bin, trace};
}

async function stageSalesforceLocalCli(directory: string, profilePaths: readonly string[], staging: string) {
  await mkdir(staging, {mode: 0o700, recursive: true});
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const {bin, trace} = await stageSalesforceCliCredential(directory, profilePaths);
  const runtime = await nativeLocalAdoptionRuntimeForTest(fileURLToPath(new URL(
    './_build/local-runtime', salesforceLocalPackage)));
  const run = (...args: string[]) => promisify(execFile)(cli, [
    '--mode', 'local', '--config-root', join(directory, 'source'), '--config-file', 'config.json',
    '--input-root', staging, ...args,
  ], {cwd: staging, timeout: 30_000, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime,
    PATH: [bin, process.env.PATH].filter(Boolean).join(delimiter)}});
  return {run, trace};
}

async function submitSalesforceQueryEffectThroughCli(
  host: UpdateHost, staging: string, document: string, {run, trace}: Awaited<ReturnType<typeof stageSalesforceLocalCli>>,
  {reviewDenied = true, nonce = 'duckdb-effect-native', siteAcquisition = false} = {},
): Promise<{kind: 'submit'} & HeldLocalUpdate> {
  const issued = await run('new-submission', '--request-id', nonce);
  const submissionRef: SubmissionReference = JSON.parse(issued.stdout);
  await writeFile(join(staging, 'native-submission.json'), issued.stdout);
  await writeFile(join(staging, 'program.json'), document);
  const refArgs = ['--submission-ref-file', 'native-submission.json'];
  const submitted = await run('run', '--program-file', 'program.json', '--format', 'aql-json', '--json',
    ...refArgs, '--request-id', nonce, '--operation-attempt-id', nonce, '--stop-before', 'commit');
  const nativeState: RunState = JSON.parse(submitted.stdout);
  const found: {ref: RunReference; submissionRef: SubmissionReference} =
    JSON.parse((await run('lookup-submission', ...refArgs)).stdout);
  assert.deepEqual(found.submissionRef, submissionRef);
  assert.ok(found.ref);

  const {client, close} = await openUpdateClient(host, 'local');
  try {
    const attached = await client.attach(found.ref);
    const held = await attached.status();
    assert.equal(held.status, 'waiting_checkpoint');
    assert.equal(held.run_id, nativeState.run_id);
    assert.ok(nativeState.checkpoint && held.checkpoint);
    const {checkpoint_id: checkpointId, checkpoint_cid: checkpointCid} = nativeState.checkpoint;
    assert.equal(checkpointId, held.checkpoint.checkpoint_id);
    assert.equal(checkpointCid, held.checkpoint.checkpoint_cid);
    if (reviewDenied) {
      const checkpoint = await updateCheckpoint(client, checkpointId, checkpointCid);
      await assert.rejects(client.reviewCheckpoint(checkpoint), {code: 'CheckpointReviewDenied'});
      const exchange = ['started', 'display', 'started', 'token', 'started', 'display'];
      // The checked Site acquisition and the registered Effect's target observation
      // have separate credential reads. A source without HTTP only uses the latter.
      const expected = siteAcquisition ? [...exchange, ...exchange] : exchange;
      assert.deepEqual((await readFile(trace, 'utf8')).trimEnd().split('\n'), expected);
    }
    return {kind: 'submit', ref: found.ref, submissionRef, held};
  } finally {
    await close();
  }
}

function registerSalesforceSourceEffectTest(
  input: 'query' | 'query-model' | 'file' | 'file-site' | 'project-csv',
  entry?: 'sdk' | 'native',
  outcome: 'approved-write' | 'immediate-write-refusal' = 'approved-write',
) {
  const immediateRefusal = outcome === 'immediate-write-refusal';
  const inferQuery = input === 'query-model';
  const mixed = input === 'file-site';
  const projectCsv = input === 'project-csv';
  const fromFile = mixed || input === 'file' || projectCsv;
  const name = immediateRefusal ? 'Model Source custody returns on a refused immediate Salesforce UPDATE' :
    projectCsv ? 'large Project CSV supplies one signed Salesforce UPDATE without a retained Source body' :
    mixed ? 'adopted File and Site supply one signed Salesforce UPDATE and its cold Result' :
    fromFile ? 'adopted File supplies one signed Salesforce UPDATE and its cold Result' :
    inferQuery ? 'adopted DuckDB Query and Model supply one signed Salesforce UPDATE and its cold Result' :
    'adopted DuckDB Query supplies one signed Salesforce UPDATE and its cold Result';
  test(entry === 'native' ? `${name} from the Native CLI` : name, async t => {
    const staging = await mkdtemp(join(tmpdir(), 'actql-effect-query-'));
    t.after(() => rm(staging, {recursive: true, force: true}));
    const fileConnection = projectCsv ? 'local' : 'files/salesforce-fixture';
    const fileResource = projectCsv ? 'orders' : 'records';
    const fileValue = 'from-adopted-file';
    const id = 'a00000000000001';
    const catalogDatabase = fromFile ? undefined : join(staging, 'records.duckdb');
    if (catalogDatabase !== undefined) {
      const consumer = process.env.ACTQL_TEST_SALESFORCE_PACKED_CONSUMER;
      const requireDuckDb = createRequire(consumer === undefined ? import.meta.url : join(consumer, 'package.json'));
      const duckdb: typeof import('@duckdb/node-api') = requireDuckDb('@duckdb/node-api');
      const database = await duckdb.DuckDBInstance.create(catalogDatabase);
      try {
        const client = await database.connect();
        try {
          await client.run(inferQuery ? 'CREATE TABLE records(id DOUBLE NOT NULL, amount VARCHAR)' :
            'CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
          await client.run(inferQuery ? "INSERT INTO records VALUES (0, NULL), (1, 'urgent')" :
            'INSERT INTO records VALUES (0, NULL), (1, 10)');
        } finally {
          client.closeSync();
        }
      } finally {
        database.closeSync();
      }
    }

    const csv = projectCsv ? generatedProjectCsvRows(6000, 520).body : undefined;
    if (csv !== undefined) assert.equal(Buffer.byteLength(csv), 3_166_905);
    let observeBeforeDirectWrite: (() => void) | undefined;
    const {directory, hostInput: host, mapping, org, model} =
      await installAdoptedSalesforceUpdate(t, csv !== undefined ? {
        declaredFile: {csv}, requestMemory: {retainedBytes: 512 * 1024 ** 2, executionBytes: 512 * 1024 ** 2},
      } : fromFile ? {declaredFile: {connection: fileConnection,
        sources: [{resource: 'records', alias: 'files.records',
          rows: [{key: 'original-row', id: 1, proposed_name: fileValue,
            ...(mixed ? {record_key: id} : {})}],
          schema: {key: {nullable: false, type: 'string'}, id: {nullable: false, type: 'number'},
            proposed_name: {nullable: false, type: 'string'},
            ...(mixed ? {record_key: {nullable: false, type: 'string'}} : {})},
          facts: {relation_keys: {candidate_keys: [['id'], ['key']]}}}],
      }, withSource: mixed, sourceResultName: 'answer'} : {
        catalogDatabase, inferQuery, ...(immediateRefusal ? {
          commitOutcome: 'allow',
          sourceProvider: {rejectWrites: [1], onTargetRead: () => observeBeforeDirectWrite?.()},
        } : {}),
      });
    const source = JSON.parse(await readFile(new URL(
      '../../../../scripts/fixtures/native-local-cli/source-program.json', import.meta.url), 'utf8'));
    const acquisition = source.stages[0];
    if (fromFile) {
      acquisition.inputs.records = {connector: fileConnection, resource: fileResource, view: 'records'};
      if (projectCsv) acquisition.steps[0].filter = 'id >= 0';
      const fields = projectCsv ? ['payload'] : mixed ? ['proposed_name', 'record_key'] : ['proposed_name'];
      acquisition.steps[1].select.push(...fields);
      acquisition.results.rows.fields.push(...fields);
    }
    if (model) {
      acquisition.steps[1].select.push('amount');
      acquisition.results.rows.fields.push('amount');
    }
    const site = {id: 'site', inputs: {remote: {connector: 'crm-main', resource}},
      steps: [{filter: "Id = '" + id + "'", as: 'selected'},
        {select: ['Id', 'External_Key__c'], as: 'observed'}],
      results: {rows: {from: 'observed', fields: ['Id', 'External_Key__c']}}};
    const siteJoin = {from: 'rows', as: 'joined', join: {with: 'site', kind: 'inner', max_output_rows: 1,
      on: [{left: 'record_key', right: 'Id'}],
      select: {id: 'left.id', proposed_name: 'left.proposed_name', source_key: 'right.External_Key__c'}}};
    const nextName = model ? {property: {value: {field: 'value'}, name: 'risk'}} :
      projectCsv ? 'substring(payload, 1, 20)' :
      mixed ? "concat(proposed_name, '-', source_key)" :
      fromFile ? {field: 'proposed_name'} : "CASE WHEN id = 1 THEN 'from-duckdb' ELSE 'unexpected' END";
    const document = JSON.stringify({
      ...source, id: mixed ? 'file-site-signed-effect' :
        projectCsv ? 'project-csv-signed-effect' : fromFile ? 'file-signed-effect' :
        model ? 'duckdb-model-signed-effect' : 'duckdb-signed-effect',
      stages: [acquisition, ...(mixed ? [site] : []), {
        id: 'compute',
        inputs: {rows: {result: {stage: 'acquire', result: 'rows'}},
          ...(mixed ? {site: {result: {stage: 'site', result: 'rows'}}} : {})},
        steps: [...(mixed ? [siteJoin] : []), ...(projectCsv ? [
          {from: 'rows', group: {by: ['payload'], aggregates: {id: {fn: 'count'}}}},
        ] : []), ...(model ? [
          {from: 'rows', assert_rows: {unique_by: ['id']}},
          {infer: {contract: model.configured.task.task_id, key: 'id', on_non_success: 'fail',
            input: {text: {field: 'amount'}}}, as: 'classified'},
          {filter: "outcome = 'ok'"},
        ] : []), {derive: {
          record_id: `CASE WHEN id = ${projectCsv ? 6000 : 1} THEN '${id}' ELSE 'unexpected' END`,
          next_name: nextName,
        }, as: 'selected'}],
        results: {rows: {from: 'selected', fields: ['id', 'record_id', 'next_name']}},
        effects: {save: {update: {
          target: `connector://crm-main/${resource}`, mapping: mapping.mappingRef,
          from: {result: 'rows'}, id: 'record_id', set: {Name: {field: 'next_name'}},
        }}},
      }],
    });
    const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(cli);
    const runtime = await nativeLocalAdoptionRuntimeForTest(fileURLToPath(new URL(
      './_build/local-runtime', salesforceLocalPackage)));
    const nativeEntry = entry === undefined
      ? (inferQuery ? process.env.ACTQL_TEST_SALESFORCE_QUERY_MODEL_NATIVE_ENTRY === '1'
        : process.env.ACTQL_TEST_SALESFORCE_NATIVE_ENTRY === '1')
      : entry === 'native';
    const beforeCheck = org.seen.length;
    if (fromFile && nativeEntry) {
      const file = 'check-program.json';
      await writeFile(join(staging, file), document);
      const {stdout} = await promisify(execFile)(cli, [
        '--mode', 'local', '--config-root', join(directory, 'source'), '--config-file', 'config.json',
        '--input-root', staging, 'check', '--program-file', file, '--format', 'json', '--json',
      ], {encoding: 'utf8', timeout: 30_000, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}});
      const outcome = JSON.parse(stdout);
      assert.equal(outcome.outcome, 'completed');
      assert.equal(outcome.report.verdict, 'verified', JSON.stringify(outcome.report));
    } else {
      const checking = await openUpdateClient(host, 'local');
      try {
        const outcome = await checking.client.check(JSON.parse(document),
          {kind: 'program', scope: 'bound_input'});
        assert.equal(outcome.outcome, 'completed');
        assert.equal(outcome.report.verdict, 'verified', JSON.stringify(outcome.report));
      } finally {
        await checking.close();
      }
    }
    assert.equal(org.seen.length, beforeCheck);
    if (model) assert.deepEqual(model.inputs, []);
    const writes = () => org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST');
    const siteQueries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    const initialGets = org.seen.filter(item => item.method === 'GET').length;
    if (immediateRefusal) {
      assert(model && !nativeEntry);
      const prior: {runDefinitionCid: string; held: ReturnType<typeof readModelApprovalSourceReservations>}[] = [];
      observeBeforeDirectWrite = () => {
        assert.deepEqual(writes(), []);
        const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const run = database.prepare(`SELECT json_extract(json_extract(CAST(body AS TEXT),
            '$.run_definition'), '$.run_definition_cid') AS cid
            FROM actql_records WHERE namespace = 'client_runs'`).all();
          assert.equal(run.length, 1);
          const runDefinitionCid = run[0].cid;
          assert(typeof runDefinitionCid === 'string');
          prior.push({runDefinitionCid, held: readModelApprovalSourceReservations(directory, runDefinitionCid)});
        } finally {database.close();}
      };
      const installed = await openUpdateClient(host, 'local');
      const run = await installed.client.run(document, {format: 'json',
        submissionRef: installed.client.newSubmission({nonce: 'source-held-direct-write-refusal'})});
      const state = await run.wait({signal: AbortSignal.timeout(12_000)});
      observeBeforeDirectWrite = undefined;
      assert.equal(state.status, 'failed');
      assert.equal(state.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
      assert.equal(state.result_available, false);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint, undefined);
      assert.deepEqual((await installed.client.checkpoints()).items, []);
      assert.deepEqual(model.inputs, ['urgent']);
      model.assertHealthy();
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: 'high'})],
      ]);
      assert(prior.some(({runDefinitionCid, held}) => runDefinitionCid === run.ref.runDefinitionCid &&
        held.length === 1 && held.every(({heldBytes, reservedBytes, reservedObjects}) =>
          typeof heldBytes === 'number' && heldBytes > 0 && heldBytes === reservedBytes && reservedObjects === 1)));
      const readCustody = () => readModelApprovalSourceReservations(directory, run.ref.runDefinitionCid);
      assert.deepEqual(readCustody(), []);
      const traffic = org.seen.length;
      await installed.close();
      const pid = await verifyColdUpdate({host, ref: run.ref, expectedRunId: state.run_id,
        transport: 'local', status: 'failed', result: 'answer',
        code: state.terminal_error?.code, physicalStop: 'confirmed'});
      assert.notEqual(pid, process.pid);
      assert.deepEqual(readCustody(), []);
      assert.equal(org.seen.length, traffic);
      assert.deepEqual(model.inputs, ['urgent']);
      return;
    }
    const staged = nativeEntry ? await stageSalesforceLocalCli(directory, [org.profilePath], staging) : undefined;
    const original = await (staged
      ? submitSalesforceQueryEffectThroughCli(host, staging, document, staged, {siteAcquisition: mixed})
      : runLocalUpdateStep({host, kind: 'submit', document, reportTerminal: mixed})).catch(error => {
      if (mixed) t.diagnostic(JSON.stringify({
        siteGets: org.seen.filter(item => item.method === 'GET').length - initialGets,
        siteQueries: siteQueries().length,
        patches: writes().filter(item => item.method === 'PATCH').length,
        posts: writes().filter(item => item.method === 'POST').length,
      }));
      throw error;
    });
    assert.equal(original.kind, 'submit');
    assert.deepEqual(writes(), []);
    const checkCsvCustody = () => {
      const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      try {
        const positions = assertProjectCsvSourcesHaveNoBodies(db, original.ref.runDefinitionCid);
        assert.equal(positions.length, 1);
        assert.equal(positions[0]?.[3], 'received');
        return positions;
      } finally { db.close(); }
    };
    const csvCustody = projectCsv ? checkCsvCustody() : undefined;
    if (projectCsv) assert.equal(original.held.checkpoint?.kind, 'effect_set');
    if (mixed) assert.equal(siteQueries().length, 1);
    if (model) {
      assert.equal(original.held.checkpoint?.kind, 'effect_set');
      assert.equal(original.held.result_available, false);
      model.assertHealthy();
      assert.deepEqual(model.inputs, ['urgent']);
    }
    const approved = await runLocalUpdateStep({host, kind: 'approve', original});
    assert.equal(approved.kind, 'approve');
    assert.deepEqual(writes(), []);
    const csvPath = join(directory, 'project-data', 'orders.csv');
    if (projectCsv) await rename(csvPath, csvPath + '.withheld');

    const resume = () => runLocalUpdateStep({host, kind: 'resume', original, answer: approved.answer});
    const completed = projectCsv && staged ? undefined : await resume().catch(error => {
      if (nativeEntry && model) {
        t.diagnostic(JSON.stringify({stage: 'after-original-approval',
          sourceGets: org.seen.filter(item => item.method === 'GET').length,
          effectPatches: writes().filter(item => item.method === 'PATCH').length,
          effectPosts: writes().filter(item => item.method === 'POST').length,
          modelPosts: model.inputs.length}));
      }
      throw error;
    });
    let state: RunState;
    if (projectCsv && staged) {
      state = JSON.parse((await staged.run('reconcile', original.held.run_id, '--json')).stdout);
    } else {
      assert.equal(completed?.kind, 'resume');
      state = completed.state;
    }
    assert.equal(state.status, 'succeeded');
    assert.equal(state.run_id, original.held.run_id);
    assert.equal(state.control?.physical_stop, 'confirmed');
    const expectedName = projectCsv ? 'x'.repeat(20) :
      model ? 'high' : mixed ? fileValue + '-key-1' : fromFile ? fileValue : 'from-duckdb';
    const expectedRows = [{id: projectCsv ? 6000 : 1, record_id: id, next_name: expectedName}];
    if (completed?.kind === 'resume') assert.deepEqual(completed.rows, expectedRows);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: expectedName})],
    ]);
    if (mixed) assert.equal(siteQueries().length, 1);
    const traffic = org.seen.length;
    if (!model && completed?.kind === 'resume') assertReobservedLocalUpdate(completed, await resume());
    const readEvidence = () => readCommittedRunSourceEvidence(directory, original.ref.runDefinitionCid,
      projectCsv ? [csvPath] : catalogDatabase === undefined ? [join(directory, 'query-source.json')] :
        [catalogDatabase, join(directory, 'records.duckdb')]);
    const evidence = model || fromFile ? readEvidence() : [];
    if (model || fromFile) {
      const sourceRef = fromFile ? `connector://${fileConnection}/${fileResource}#records` : 'connector://crm/main/r#v';
      const sourceRefs = mixed ? [sourceRef, `connector://crm-main/${resource}#records`] : [sourceRef];
      assert.deepEqual(evidence.map(entry => entry.source_ref).sort(), sourceRefs.sort());
      for (const entry of evidence) assert.match(entry.source_evidence_cid, /^sha256:[a-f0-9]{64}$/u);
    }
    const submissionFile = 'submission.json';
    const refFile = 'run.json';
    await Promise.all([
      writeFile(join(staging, submissionFile), canonicalJson(original.submissionRef)),
      writeFile(join(staging, refFile), canonicalJson(original.ref)),
    ]);
    const reopened = execFileSync(cli, ['--mode', 'local', '--config-root', join(directory, 'source'),
      '--config-file', 'config.json', '--input-root', staging,
      'read', '--ref-file', refFile, '--submission-ref-file', submissionFile,
      '--result-name', 'answer', '--attempt-id', fromFile ? 'file-effect-cold' : 'duckdb-effect-cold', '--purpose', 'inspection',
      '--format', 'jsonl', '--max-output-bytes', '65536'], {encoding: 'utf8', timeout: 30_000,
      env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}});
    assert.deepEqual(reopened.trimEnd().split('\n').map(row => JSON.parse(row)), expectedRows);
    assert.equal(org.seen.length, traffic);
    if (model) {
      model.assertHealthy();
      assert.deepEqual(model.inputs, ['urgent']);
    }
    if (model || fromFile) assert.deepEqual(readEvidence(), evidence);
    if (csvCustody !== undefined) assert.deepEqual(checkCsvCustody(), csvCustody);
  });
}

export function registerSalesforceQueryModelEffectTest() {
  registerSalesforceSourceEffectTest('query-model');
  registerSalesforceSourceEffectTest('query-model', 'sdk', 'immediate-write-refusal');
}

export function registerSalesforceFileEffectTest() {
  registerSalesforceSourceEffectTest('file', 'sdk');
  registerSalesforceSourceEffectTest('file', 'native');
  registerSalesforceSourceEffectTest('project-csv', 'sdk');
  registerSalesforceSourceEffectTest('project-csv', 'native');
}

export function registerSalesforceFileSiteEffectTest() {
  registerSalesforceSourceEffectTest('file-site', 'sdk');
  registerSalesforceSourceEffectTest('file-site', 'native');
}

async function checkAdoptedSalesforceIdentities(
  fixture: Awaited<ReturnType<typeof installAdoptedSalesforceUpdate>>,
  expected: 'verified' | 'ConnectorBinding' | 'ConflictingSelector',
  httpsAttempts = 1,
) {
  const {directory, configurationDirectory, mapping, org, credentialRequests, open} = fixture;
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const runtime = await nativeLocalAdoptionRuntimeForTest(fileURLToPath(new URL(
    './_build/local-runtime', salesforceLocalPackage)));
  const file = 'check-source-update.json';
  const document = readComputeEffectProgram(mapping.mappingRef);
  await writeFile(join(directory, file), document, {mode: 0o600, flag: 'wx'});
  const traffic = org.seen.length;
  const assertStaticOnly = () => {
    assert.equal(credentialRequests(), 0);
    assert.equal(org.seen.length, traffic);
    readSourceJournal(directory, db => {
      assert.deepEqual(db.prepare(`SELECT namespace FROM actql_records
        WHERE namespace IN ('client_runs', 'client_effect_ledger_entries', 'client_local_grant_originals')
           OR namespace GLOB 'native-credential-outcome:*'
        UNION ALL SELECT namespace FROM actql_claims WHERE namespace GLOB 'native-credential-use:*'`).all(), []);
    });
  };
  const result = spawnSync(cli, ['--mode', 'local', '--config-root', configurationDirectory,
    '--config-file', 'config.json', '--input-root', directory,
    'check', '--program-file', file, '--format', 'json', '--json'],
  {cwd: directory, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, encoding: 'utf8', timeout: 15_000});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  if (expected === 'verified') {
    assert.equal(result.status, 0, result.stderr);
    const checked = JSON.parse(result.stdout);
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report.verdict, 'verified', result.stdout);
    assert.equal(checked.report.scope.kind, 'bound_input');
  } else {
    assert.equal(result.status, 1, result.stdout);
    assert.match(result.stderr, /InstalledCheckEnvironmentConflict/u);
  }
  assertStaticOnly();
  if (expected === 'verified') {
    for (const transport of ['local', 'https'] as const) {
      const {client, close} = await open(transport);
      try {
        const checked = await client.check(JSON.parse(document), {kind: 'program', scope: 'bound_input'});
        assert.equal(checked.outcome, 'completed');
        assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
      } finally {await close();}
      assertStaticOnly();
    }
    return;
  }
  for (let attempt = 0; attempt < httpsAttempts; attempt++) {
    await assert.rejects(open('https'), error => {
      const failure = error as {code?: string; cleanupPending?: boolean; cause?: {code?: string; cause?: unknown}};
      assert.equal(failure.code, 'InstalledHostInitializationFailed');
      assert.equal(failure.cleanupPending, false);
      assert.equal(failure.cause?.code, 'InstalledCheckEnvironmentConflict');
      assert.equal(failure.cause?.cause, expected);
      return true;
    });
    assertStaticOnly();
  }
  await assert.rejects(open('local'), {code: 'InstalledCheckEnvironmentConflict', cause: expected});
  assertStaticOnly();
}

export function registerSalesforceApprovalTests() {
  registerSalesforceSourceEffectTest('query');
  for (const [entry, name] of [
    ['cli', 'adopted Salesforce ReadAccess uses the registered reviewer through cli'],
    ['cli-replaced-key', 'adopted Salesforce ReadAccess refuses a replaced registered reviewer key from the CLI'],
    ['cli-foreign-mapping', 'adopted Salesforce ReadAccess refuses a changed Mapping identity before CLI transmission'],
    ['cli-revoked-target', 'adopted Salesforce ReadAccess refuses revoked target access before CLI transmission'],
    ['sdk', 'adopted Salesforce ReadAccess uses the registered reviewer through sdk'],
  ] as const) {
    test(name, async t => {
      const id = 'a00000000000001';
      const options = {initialTransport: 'local', valuesIds: [id], targetReadOutcome: 'delegate',
        effectReviewReaders: [principal], storeObjects: 9,
        namedReadReviewer: true} as const;
      const installation = await installAdoptedSalesforceUpdate(t, options);
      const {directory, configurationDirectory, hostInput, open, org, readSigner, members} = installation;
      assert.ok(readSigner);
      const first = org.seen.length;
      const reviewerGrants = () => readSourceJournal(directory, db => db.prepare(`
        SELECT body FROM actql_records WHERE namespace = 'client_local_grant_originals' ORDER BY record_key
      `).all().map(({body}) => JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')))
        .filter(original => original.signing_purpose === 'reviewer_proof').map(original => JSON.parse(original.grant)));
      assert.deepEqual(reviewerGrants(), []);

      const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
      assert.ok(cli);
      const {bin} = await stageSalesforceCliCredential(directory,
        members.map(member => join(configurationDirectory, member.installation.site_file)));
      const runtime = await nativeLocalAdoptionRuntimeForTest(fileURLToPath(new URL(
        './_build/local-runtime', salesforceLocalPackage)));
      const native = (...args: string[]) => promisify(execFile)(cli, ['--mode', 'local',
        '--config-root', configurationDirectory, '--config-file', 'config.json',
        '--input-root', directory, ...args],
      {cwd: directory, timeout: 15_000, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime,
        PATH: [bin, process.env.PATH].filter(Boolean).join(delimiter)}});
      const nonce = 'salesforce-named-read-reviewer';
      const original = await holdAdoptedSalesforceUpdate(t, nonce, options, installation);
      const {run: {ref}, held, signer, submissionRef} = original;
      const checkpoint = held.checkpoint;
      assert.equal(checkpoint?.kind, 'read_access');
      assert.equal(org.seen.length, first);
      assert.deepEqual(reviewerGrants(), []);
      await writeFile(join(directory, 'named-read-ref.json'), canonicalJson(ref), {mode: 0o600, flag: 'wx'});
      await writeFile(join(directory, 'named-read-submission.json'), canonicalJson(submissionRef),
        {mode: 0o600, flag: 'wx'});
      const savedStatus = async (): Promise<RunState> => {
        const {stdout} = await native('status', '--ref-file', 'named-read-ref.json',
          '--submission-ref-file', 'named-read-submission.json', '--json');
        const saved = JSON.parse(stdout);
        assert.deepEqual(saved.ref, ref);
        assert.deepEqual(saved.submissionRef, submissionRef);
        assert.equal(saved.state.run_id, held.run_id);
        return saved.state;
      };
      const startedAt = performance.now();
      const signal = AbortSignal.timeout(15_000);
      const targetPath = '/services/data/v62.0/sobjects/' + resource;
      const expectedReads = [['GET', targetPath + '/describe'], ['GET', targetPath + '/' + id]];
      const calls = () => org.seen.slice(first).map(({method, path}) => [method, path?.split('?')[0]]);
      let savedAnswer: SignedCheckpointAnswer | undefined;
      if (entry !== 'sdk') {
        const installedKey = () => readSourceJournal(directory, db => {
          const row = db.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?')
            .get('client_local_installation_originals', readSigner.signingFile);
          assert.ok(row);
          return {revision: row.revision, digest: createHash('sha256').update(row.body as Uint8Array).digest('hex')};
        });
        const keyOriginal = installedKey();
        assert.equal(keyOriginal.revision, 0);
        const unavailable = (error: {stderr?: string}) =>
          /LocalConfiguredCheckpointSignerUnavailable/u.test(error.stderr ?? '');
        const approve = (reviewer: string) =>
          native('approve', checkpoint.checkpoint_id, '--signer', reviewer, '--wait', '--json');
        await assert.rejects(approve('unregistered-read-reviewer'), unavailable);
        assert.deepEqual(reviewerGrants(), []);
        assert.equal(org.seen.length, first);
        if (entry === 'cli-replaced-key') {
          const key = readSigner.privateKeyPath;
          const original = await stat(key, {bigint: true});
          await copyFile(key, key + '.replacement', constants.COPYFILE_EXCL);
          await rename(key + '.replacement', key);
          assert.notEqual((await stat(key, {bigint: true})).ino, original.ino);
          await assert.rejects(approve(readSigner.reviewerId), unavailable);
          const saved = await savedStatus();
          assert.equal(saved.status, 'waiting_checkpoint');
          assert.deepEqual(saved.checkpoint, checkpoint);
          assert.deepEqual(installedKey(), keyOriginal);
          assert.deepEqual(reviewerGrants(), []);
          assert.equal(org.seen.length, first);
          return;
        }
        if (entry === 'cli-foreign-mapping' || entry === 'cli-revoked-target') {
          const originalRows = () => readSourceJournal(directory, db => db.prepare(`
            SELECT namespace, record_key, revision, body FROM actql_records
            WHERE namespace IN ('client_runs', 'client_run_checkpoint_archives',
              'client_local_grant_originals', 'client_local_signing_result_originals', 'effect_capture_custody')
            ORDER BY namespace, record_key
          `).all().map(({namespace, record_key, revision, body}) => ({
            namespace, record_key, revision, digest: createHash('sha256').update(body as Uint8Array).digest('hex'),
          })));
          const before = originalRows();
          assert.equal(before.filter(row => row.namespace === 'client_runs').length, 1);
          const [member] = members;
          assert.ok(member);
          const target = entry === 'cli-foreign-mapping'
            ? join(configurationDirectory, member.installation.publication_file)
            : hostInput.accountPath;
          const original = JSON.parse(await readFile(target, 'utf8'));
          if (entry === 'cli-foreign-mapping') {
            const [mapping] = original.mappings as {mapping_cid: string; write: {resource: string}}[];
            assert.ok(mapping);
            assert.equal(mapping.write.resource, resource);
            assert.match(mapping.mapping_cid, /^sha256:[0-9a-f]{64}$/u);
            const foreign = `sha256:${createHash('sha256').update('foreign-mapping:' + mapping.mapping_cid).digest('hex')}`;
            assert.notEqual(foreign, mapping.mapping_cid);
            mapping.mapping_cid = foreign;
          } else {
            const entry = original.entries.find((permission: {entry_id: string}) =>
              permission.entry_id === 'salesforce-target-read');
            assert.equal(entry?.outcome, 'delegate');
            entry.outcome = 'deny';
          }
          await writeFile(target, canonicalJson(original), {mode: 0o600});
          const issue = entry === 'cli-foreign-mapping' ? 'SourceChanged' : 'CustodyLost';
          const failure = await approve(readSigner.reviewerId).then(
            () => assert.fail('Changed adoption original must refuse CLI approval'), error => error);
          assert.equal(failure.code, 1);
          assert.deepEqual(originalRows(), before);
          assert.deepEqual(installedKey(), keyOriginal);
          assert.deepEqual(calls(), []);
          assert.equal(failure.stderr?.trim(),
            'actql-native-client: LocalCommandPreparationUnavailable:adoption-open:adoption-capture:AdoptionOriginal:' + issue);
          return;
        }
        await approve(readSigner.reviewerId);
        assert.deepEqual(installedKey(), keyOriginal);
      } else {
        assert.ok(signer);
        const {client, close} = await open('local');
        try {
          const original = await client.attach(ref, {signal});
          const {items} = await client.checkpoints({checkpointId: checkpoint.checkpoint_id});
          assert.equal(items.length, 1);
          const [review] = items;
          assert.equal(review.kind, 'read_access');
          assert.equal(review.phase, 'preflight');
          assert.equal(review.checkpointCid, checkpoint.checkpoint_cid);
          const foreign = await signCheckpointAnswer(review, 'approved', {...signer, reviewerId: readSigner.reviewerId});
          const rejected = await client.resolveCheckpoints([foreign], {signal});
          assert.deepEqual(rejected.results.map(item => item.status), ['invalid']);
          assert.deepEqual((await original.status({signal})).checkpoint, checkpoint);
          assert.deepEqual(reviewerGrants(), []);
          assert.equal(org.seen.length, first);
          const signed = await signCheckpointAnswer(review, 'approved',
            {...readSigner, authorityScopeCid: ref.authorityScopeCid});
          const accepted = await client.resolveCheckpoints([signed], {signal});
          assert.deepEqual(accepted.results.map(item => [item.status, item.checkpointCid]),
            [['committed', checkpoint.checkpoint_cid]]);
          assert.deepEqual(accepted.signed, [signed]);
          savedAnswer = signed;
          const signedAt = performance.now();
          await original.wait({signal}).catch(error => {
            const observed = calls();
            t.diagnostic(JSON.stringify({stage: 'wait-after-read-approval',
              elapsedMs: Math.round(performance.now() - startedAt),
              approvalCommittedMs: Math.round(signedAt - startedAt),
              describeGets: observed.filter(([method, path]) => method === 'GET' && path === targetPath + '/describe').length,
              targetGets: observed.filter(([method, path]) => method === 'GET' && path === targetPath + '/' + id).length,
              totalProviderRequests: observed.length}));
            throw error;
          });
        } finally {await close();}
      }

      assert.deepEqual(calls(), expectedReads);
      const grants = reviewerGrants();
      assert.equal(grants.length, entry === 'sdk' ? 0 : 2);
      for (const grant of grants) {
        assert.equal(grant.key_id, readSigner.keyId);
        assert.equal(grant.checkpoint_kind, 'read_access');
        assert.equal(grant.checkpoint_cid, checkpoint.checkpoint_cid);
      }
      const cold = await savedStatus();
      assert.equal(cold.status, 'waiting_checkpoint');
      assert.equal(cold.checkpoint?.kind, 'effect_set');
      assert.notEqual(cold.checkpoint.checkpoint_cid, checkpoint.checkpoint_cid);
      assert.equal(cold.control?.physical_stop, 'confirmed');
      if (entry === 'sdk') {
        assert.ok(savedAnswer);
        const replay = await runLocalUpdateStep({host: hostInput, kind: 'replay-read',
          original: {ref, held, submissionRef}, answer: savedAnswer});
        assert.equal(replay.kind, 'replay-read');
        assert.notEqual(replay.pid, process.pid);
        assert.equal(replay.state.run_id, held.run_id);
        assert.deepEqual(replay.state.checkpoint, cold.checkpoint);
        assert.deepEqual(replay.state.control, cold.control);
        const later = await open('local');
        try {
          const {items} = await later.client.checkpoints({checkpointId: cold.checkpoint.checkpoint_id});
          assert.equal(items.length, 1);
          const [review] = items;
          assert.equal(review.kind, 'effect_set');
          assert.equal(review.checkpointCid, cold.checkpoint.checkpoint_cid);
          const wrongKind = await signCheckpointAnswer(review, 'approved',
            {...readSigner, authorityScopeCid: ref.authorityScopeCid});
          const denied = await later.client.resolveCheckpoints([wrongKind], {signal: AbortSignal.timeout(15_000)});
          assert.deepEqual(denied.results.map(item => [item.checkpointCid, item.status]),
            [[cold.checkpoint.checkpoint_cid, 'invalid']]);
        } finally {await later.close();}
      } else {
        await assert.rejects(native('approve', cold.checkpoint.checkpoint_id, '--signer', readSigner.reviewerId,
          '--wait', '--json'),
        (error: {stderr?: string}) => /LocalConfiguredCheckpointSignerUnavailable/u.test(error.stderr ?? ''));
      }
      const afterDenied = await savedStatus();
      assert.deepEqual(afterDenied.checkpoint, cold.checkpoint);
      assert.deepEqual(afterDenied.control, cold.control);
      assert.deepEqual(reviewerGrants(), grants);
      assert.deepEqual(calls(), expectedReads);
    });
  }

  test('adopted Local Salesforce UPDATE is held, approved and applied once across processes', async t => {
    const {hostInput: host, mapping, org} = await installAdoptedSalesforceUpdate(t, {});
    const id = 'a00000000000001';
    const writes = () => org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST');
    const original = await runLocalUpdateStep({host, kind: 'submit',
      document: salesforceValuesUpdateDocument(mapping.mappingRef, [id])});
    assert.equal(original.kind, 'submit');
    assert.deepEqual(writes(), []);
    const approved = await runLocalUpdateStep({host, kind: 'approve', original});
    assert.equal(approved.kind, 'approve');
    assert.deepEqual(writes(), []);

    const resume = () => runLocalUpdateStep({host, kind: 'resume', original, answer: approved.answer});
    const completed = await resume();
    assert.equal(completed.kind, 'resume');
    assert.equal(completed.state.control?.physical_stop, 'confirmed');
    assert.deepEqual(completed.rows, [{id}]);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})],
    ]);
    const traffic = org.seen.length;
    assertReobservedLocalUpdate(completed, await resume());
    assert.equal(org.seen.length, traffic);
  });

  for (const hostSignOutcome of ['deny', 'allow'] as const) {
    test(`adopted Local Host Sign ${hostSignOutcome} keeps the original UPDATE and Review across processes`, async t => {
      const id = 'a00000000000001';
      const {directory, held, hostInput, open, org, run, writes} = await holdAdoptedSalesforceUpdate(
        t, 'local-host-sign', {initialTransport: 'local', valuesIds: [id], effectReviewReaders: [principal], hostSignOutcome});
      assert.ok(held.checkpoint);
      const account = await readFile(hostInput.accountPath);
      const attempts = () => readSourceJournal(directory, database => database.prepare(`
        SELECT namespace, record_key, revision FROM actql_records
        WHERE namespace IN ('client_runs', 'client_local_grant_originals', 'client_local_signing_candidate_originals',
          'client_local_signing_result_originals', 'client_local_host_attestation_prepared_originals',
          'client_effect_response_meta', 'client_effect_row_receipt')
        ORDER BY namespace, record_key`).all());
      const before = attempts();
      assert.deepEqual(before.map(row => row.namespace), ['client_runs']);
      const initial = org.seen.length;
      const {client, close} = await open('local');
      let review: string;
      try {
        const original = await client.attach(run.ref);
        assert.deepEqual(original.ref, run.ref);
        assert.deepEqual(await original.status(), held);
        review = await originalUpdateReview(client, held);
        assert.equal(org.seen.length, initial);
        if (hostSignOutcome === 'deny') {
          await assert.rejects(client.approve(held.checkpoint.checkpoint_id), {
            code: 'ExecutionAuthorizationDenied',
            authorization: {action: 'deny', reason: 'explicit', tuple: {operation: 'sign'}},
          });
          assert.deepEqual(await original.status(), held);
          assert.equal(await originalUpdateReview(client, held), review);
        } else {
          const reply = await client.approve(held.checkpoint.checkpoint_id);
          assert.equal(reply.signed.length, 1);
          assert.deepEqual(reply.results.map(result => result.status), ['committed']);
          const terminal = await original.wait({signal: AbortSignal.timeout(12_000)});
          assert.equal(terminal.run_id, held.run_id);
          assert.equal(terminal.status, 'succeeded');
        }
      } finally {await close();}
      const cold = {host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: 'local'} as const;
      const traffic = org.seen.length;
      if (hostSignOutcome === 'deny') {
        assert.equal(traffic, initial);
        assert.deepEqual(attempts(), before);
        assert.notEqual(await verifyColdUpdate({...cold, status: 'waiting_checkpoint', held, review}), process.pid);
        assert.deepEqual(attempts(), before);
        assert.deepEqual(writes(), []);
      } else {
        assert.notEqual(await verifyColdUpdate({...cold, status: 'succeeded', result: 'answer', rows: [{id}]}), process.pid);
        assert.deepEqual(writes().map(item => item.method), ['PATCH']);
      }
      assert.equal(org.seen.length, traffic);
      assert.deepEqual(await readFile(hostInput.accountPath), account);
    });
  }

  test('an immediate Salesforce target read is authorized again before the approved UPDATE', async t => {
    const id = 'a00000000000001';
    const decisions: HostDecisionView[] = [];
    const decide: HostDecider = view => {
      decisions.push(view);
      if (view.boundary === 'effect_commit') return {decision: 'defer', subject: view.subject};
      return {decision: 'permit', subject: view.subject, authority: principal, claims: view.requiredClaims};
    };
    const {open, org, run: {ref}, held, writes} = await holdAdoptedSalesforceUpdate(t,
      'salesforce-immediate-read', {initialTransport: 'local', valuesIds: [id], targetReadOutcome: 'delegate',
        effectReviewReaders: [principal], decide});
    assert.equal(held.checkpoint?.kind, 'effect_set');
    const reads = () => decisions.filter(view => view.boundary === 'acquisition');
    const [first] = reads();
    assert.equal(reads().length, 1);
    assert.deepEqual(first.tuple, {principal, connection: 'salesforce:' + org.orgId, resource, operation: 'read'});
    assert.deepEqual(first.requiredClaims, ['invocation_scope_approved']);
    assert.deepEqual(writes(), []);

    const {client, close} = await open('local', undefined, decide);
    const run = await client.attach(ref);
    const response = await client.approve(held.checkpoint.checkpoint_id);
    assert.deepEqual(response.results.map(item => item.status), ['committed']);
    const applied = await run.wait({signal: AbortSignal.timeout(15_000)});
    assert.equal(applied.run_id, held.run_id);
    assert.equal(applied.status, 'succeeded', JSON.stringify(applied));
    assert.deepEqual(reads(), [first, first]);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      [['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})]]);
    await close();
  });

  for (const [storeObjects, title] of [
    [9, 'a signed Salesforce target read resumes only its original Run across the CLI and a cold SDK'],
    [8, 'a signed Salesforce target read preserves the Store capacity failure for the next review'],
  ] as const) test(title, async t => {
    const id = 'a00000000000001';
    const entered = Promise.withResolvers<void>();
    const returnRead = Promise.withResolvers<void>();
    let hold = false;
    // The three authenticated read holdings and six waiting UPDATE objects
    // must fit together. The separate Effect review occupies the final slot.
    const options = {initialTransport: 'local', valuesIds: [id], targetReadOutcome: 'delegate',
      effectReviewReaders: [principal], storeObjects,
      sourceProvider: {onTargetRead() {
        if (hold) {
          entered.resolve();
          return returnRead.promise;
        }
      }}} as const;
    const installation = await installAdoptedSalesforceUpdate(t, options);
    const {org, hostInput: host, open, directory} = installation;
    const initial = org.seen.length;
    const traffic = () => org.seen.slice(initial).map(({method, path}) => [method, path?.split('?')[0]]);
    const signingRows = () => readSourceJournal(directory, database => database.prepare(`
      SELECT namespace, record_key, revision FROM actql_records
      WHERE namespace IN ('client_local_grant_originals', 'client_local_signing_candidate_originals',
                          'client_local_signing_result_originals', 'client_local_host_attestation_prepared_originals')
      ORDER BY namespace, record_key
    `).all());
    const {run: {ref}, held, submissionRef, signer} = await holdAdoptedSalesforceUpdate(t,
      'salesforce-preflight-original', options, installation);
    assert.equal(held.checkpoint?.kind, 'read_access', JSON.stringify(held));
    assert.deepEqual(traffic(), []);
    assert.deepEqual(signingRows(), []);

    const refFile = join(directory, 'run.json');
    const submissionFile = join(directory, 'submission.json');
    await writeFile(refFile, canonicalJson(ref), {mode: 0o600, flag: 'wx'});
    await writeFile(submissionFile, canonicalJson(submissionRef), {mode: 0o600, flag: 'wx'});
    const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(cli);
    const runtime = await nativeLocalAdoptionRuntimeForTest(fileURLToPath(new URL(
      './_build/local-runtime', salesforceLocalPackage)));
    const status = (): RunState => {
      const saved = JSON.parse(execFileSync(cli, ['--mode', 'local', '--config-root',
        installation.configurationDirectory, '--config-file', 'config.json', '--input-root', directory,
        'status', '--ref-file', 'run.json', '--submission-ref-file', 'submission.json', '--json'],
      {cwd: directory, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, encoding: 'utf8', timeout: 15_000}));
      assert.deepEqual(saved.ref, ref);
      assert.deepEqual(saved.submissionRef, submissionRef);
      return saved.state;
    };
    const {client, close} = await open('local');
    const original = await client.attach(ref);
    assert.deepEqual((await original.status()).checkpoint, held.checkpoint);
    const {items} = await client.checkpoints({checkpointId: held.checkpoint.checkpoint_id});
    assert.equal(items.length, 1);
    const [checkpoint] = items;
    assert.equal(checkpoint.kind, 'read_access');
    assert.equal(checkpoint.checkpointCid, held.checkpoint.checkpoint_cid);
    assert.equal(checkpoint.phase, 'preflight');
    const projection = JSON.parse(Buffer.from((await client.reviewCheckpoint(checkpoint)).bytes).toString('utf8'));
    assert.equal(projection.scope.run_definition_cid, ref.runDefinitionCid);
    assert.equal(projection.scope.authority_scope_cid, ref.authorityScopeCid);
    assert.deepEqual(projection.scope.target.readTuple,
      {connection: 'salesforce:' + org.orgId, resource, operation: 'read'});

    // A valid signature over the same ID and reviewer but another scope
    // cannot satisfy this Checkpoint or advance the provider.
    const foreign = await signCheckpointAnswer({...checkpoint,
      requiredArtifact: {...checkpoint.requiredArtifact, cid: ref.runDefinitionCid}}, 'approved', signer);
    const refused = await client.resolveCheckpoints([foreign]);
    assert.deepEqual(refused.results.map(item => item.status), ['invalid']);
    assert.deepEqual((await original.status()).checkpoint, held.checkpoint);
    assert.deepEqual(traffic(), []);
    assert.deepEqual(signingRows(), []);

    // Keep the actual GET open while the same Host authenticates a retry.
    // The original Work alone can finish that read and enter the next gate.
    const deadline = AbortSignal.timeout(15_000);
    const onTimeout = () => entered.reject(deadline.reason);
    deadline.addEventListener('abort', onTimeout, {once: true});
    hold = true;
    let answer;
    let closing;
    try {
      [answer] = await Promise.all([client.approve(checkpoint.checkpointId), entered.promise]);
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      assert.equal(answer.signed.length, 1);
      const resuming = await original.status();
      assert.equal(resuming.status, 'resuming');
      const activeRows = signingRows();
      const repeated = await client.resolveCheckpoints(answer.signed, {signal: deadline});
      assert.deepEqual(repeated.results, answer.results.map(result => ({...result, status: 'duplicate'})));
      assert.deepEqual((await client.resolveCheckpoints([foreign])).results.map(item => item.status), ['invalid']);
      assert.equal((await original.status()).revision, resuming.revision);
      assert.deepEqual(signingRows(), activeRows);

      // The confirmed answer has handed the GET to the Host. Closing the
      // answering connection must let that one Work return the response.
      closing = close();
      // Keep the reply outstanding past the first shutdown poll. The
      // acknowledged read still owns both its request and the closing lease.
      assert.equal(await Promise.race([
        closing.then(() => 'closed'),
        sleep(1_350, 'reading', {signal: deadline}),
      ]), 'reading');
    } finally {
      hold = false;
      deadline.removeEventListener('abort', onTimeout);
      returnRead.resolve();
    }
    await closing;
    const reader = await open('local');
    const reopened = await reader.client.attach(ref);
    const after = await reopened.wait({signal: AbortSignal.timeout(15_000)});
    assert.equal(after.run_id, held.run_id);
    assert.equal(after.control?.physical_stop, 'confirmed');
    if (storeObjects === 9) {
      assert.equal(after.status, 'waiting_checkpoint', JSON.stringify(after));
      assert.equal(after.checkpoint?.kind, 'effect_set', JSON.stringify(after));
      assert.notEqual(after.checkpoint.checkpoint_cid, checkpoint.checkpointCid);
    } else {
      assert.equal(after.status, 'failed', JSON.stringify(after));
      assert.equal(after.checkpoint, undefined);
      assert.equal(after.result_available, false);
      assert.deepEqual(after.terminal_error, {code: 'ACTQL_E_UNPUBLISHED_RUN',
        message: 'Saving the Effect review exceeded the Store capacity.'});
    }
    const target = '/services/data/v62.0/sobjects/' + resource;
    assert.deepEqual(traffic(), [['GET', target + '/describe'], ['GET', target + '/' + id]]);
    await reader.close();

    const observed = org.seen.length;
    const signed = signingRows();
    assert(signed.some(row => row.namespace === 'client_local_signing_result_originals'));
    const replay = await runLocalUpdateStep({host, kind: 'replay-read', original: {ref, held, submissionRef},
      answer: answer.signed[0]});
    assert.equal(replay.kind, 'replay-read');
    assert.notEqual(replay.pid, process.pid);
    for (const cold of [replay.state, status()]) {
      assert.equal(cold.run_id, held.run_id);
      assert.equal(cold.revision, after.revision);
      assert.equal(cold.status, after.status);
      assert.deepEqual(cold.checkpoint, after.checkpoint);
      assert.deepEqual(cold.control, after.control);
      assert.equal(cold.result_available, after.result_available);
      assert.deepEqual(cold.terminal_error, after.terminal_error);
    }
    assert.deepEqual(signingRows(), signed);
    assert.equal(org.seen.length, observed);
    t.diagnostic(JSON.stringify({sdkPid: process.pid, coldSdkPid: replay.pid, runId: held.run_id,
      approved: traffic(), additionalProviderRequests: org.seen.length - observed}));
  });

  for (const transport of ['local', 'https'] as const) {
    test(`adopted Salesforce retries the original Journal close after recovery (${transport})`, async t => {
      const id = 'a00000000000001';
      const fixture = await holdAdoptedSalesforceUpdate(t, `update-journal-close-${transport}`,
        {initialTransport: transport, valuesIds: [id]});
      const {directory, held, hostInput, open, org, run, writes} = fixture;
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      const fault = failFirstCombinedJournalClose(directory, t.mock);
      const resumed = await open(transport);
      const attached = await resumed.client.attach(run.ref);
      const state = await attached.reconcile();
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control?.physical_stop, 'confirmed');
      const rows = await attached.result('answer').all();
      assert.deepEqual(rows, [{id}]);
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})],
      ]);
      const traffic = org.seen.length;

      fault.arm();
      await assert.rejects(resumed.close(), {code: 'ClientCleanupPending'});
      fault.assertPending();
      await resumed.close();
      fault.assertClosed();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: transport === 'local' ? 'https' : 'local',
        status: 'succeeded', rows, result: 'answer', physicalStop: 'confirmed'});
      assert.equal(org.seen.length, traffic);
    });
  }

  test('adopted HTTPS retries the Salesforce credential Journal close after recovery', async t => {
    const id = 'a00000000000001';
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-credential-journal-close', {valuesIds: [id]});
    const {directory, held, hostInput, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);
    const host = await open('https');
    const original = await host.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);

    // Capture the connection that committed this PATCH's credential outcome.
    // A read-only observer of the same combined database cannot satisfy this cut.
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journal = join(directory, stateDirectory, journalDatabaseFile);
    const execute = DatabaseSync.prototype.exec;
    let credentialOwner: DatabaseSync | undefined;
    const capture = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = execute.call(this, sql);
      if (!credentialOwner && sql === 'COMMIT' && writes().length === 1 && this.location('main') === journal) {
        const outcome = this.prepare(`SELECT 1 FROM actql_claims c
          JOIN actql_records u ON u.namespace = c.namespace AND u.record_key = c.claim_key
          JOIN actql_records o ON o.namespace = replace(c.namespace, 'native-credential-use:', 'native-credential-outcome:')
            AND o.record_key = c.claim_key
          JOIN actql_records m ON m.namespace = 'client_effect_response_meta'
            AND substr(m.body, 1, instr(m.body, char(10))) = substr(u.body, 1, instr(u.body, char(10)))
          WHERE c.namespace GLOB 'native-credential-use:*' AND CAST(o.body AS TEXT) = ?`).get('succeeded\n204');
        if (outcome) credentialOwner = this;
      }
      return result;
    });
    const state = await original.reconcile({signal: AbortSignal.timeout(12_000)});
    capture.mock.restore();
    assert.ok(credentialOwner);
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.status, 'succeeded');
    assert.equal(state.control?.physical_stop, 'confirmed');
    const rows = [{id}];
    assert.deepEqual(await original.result('answer').all(), rows);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      [['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})]]);
    const traffic = org.seen.length;

    const close = DatabaseSync.prototype.close;
    const failedClose = new Error('InjectedSalesforceCredentialJournalCloseFailure');
    const owners: DatabaseSync[] = [];
    const fault = t.mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync) {
      if (this === credentialOwner) {
        owners.push(this);
        if (owners.length === 1) throw failedClose;
      }
      return close.call(this);
    });
    await assert.rejects(host.close(), {code: 'ClientCleanupPending'});
    assert.equal(owners.length, 1);
    const [owner] = owners;
    assert.equal(owner?.isOpen, true);
    assert.equal(org.seen.length, traffic);
    await host.close();
    assert.equal(owners.length, 2);
    assert.strictEqual(owners[1], owner);
    assert.equal(owner?.isOpen, false);
    fault.mock.restore();

    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'https', status: 'succeeded', result: 'answer', rows, physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
    assert.equal(writes().length, 1);
  });

  test('adopted Local and HTTPS disclose the sealed Salesforce Review to a configured reader', async t => {
    const id = 'a00000000000001';
    const {held, hostInput, open, org, run, signer, writes} = await holdAdoptedSalesforceUpdate(t,
      'salesforce-preview-reader', {effectReviewReaders: [principal], valuesIds: [id]});
    assert.ok(held.checkpoint);
    const {checkpoint_id, checkpoint_cid} = held.checkpoint;
    let original: Uint8Array | undefined;
    for (const transport of ['local', 'https'] as const) {
      const {client, close} = await open(transport);
      try {
        const traffic = org.seen.length;
        const summary = await updateCheckpoint(client, checkpoint_id, checkpoint_cid);
        const review = await client.reviewCheckpoint(summary);
        assert.equal(review.checkpointCid, checkpoint_cid);
        assert.equal(review.artifactCid, summary.reviewProjectionCid);
        const projection = JSON.parse(new TextDecoder().decode(review.bytes));
        assert.equal(projection.version, 'actql-review-projection/0.1');
        assert.equal(projection.review_projection_cid, review.artifactCid);
        assert.equal(projection.effect_preview_cid, summary.requiredArtifact.cid);
        assert.equal(projection.sensitivity, 'restricted');
        assert.equal(projection.retention_class, 'approval-evidence');
        assert.equal(projection.encryption_required, true);
        assert.deepEqual(projection.approval_claims, ['effect_scope_approved']);
        assert.equal(projection.displayed_scope.effects.length, 1);
        assert.equal(projection.displayed_scope.effects[0].target, `connector://crm-main/${resource}`);
        assert.equal(projection.displayed_scope.effects[0].count, 1);
        assert.equal(projection.displayed_rows.length, 1);
        const [row] = projection.displayed_rows;
        assert.deepEqual(row.before, {state: 'present', value: {Name: 'record-1'}});
        assert.deepEqual(row.after, {state: 'present', value: {Name: id}});
        assert.equal(Object.hasOwn(projection, 'executed'), false);
        assert.equal(Object.hasOwn(projection, 'effects'), false);
        if (original === undefined) original = review.bytes;
        else assert.deepEqual(review.bytes, original);
        await assert.rejects(client.reviewCheckpoint(summary, {maxBytes: review.bytes.byteLength - 1}),
          {code: 'CheckpointReviewTooLarge'});
        await assert.rejects(client.reviewCheckpoint('sha256:' + '0'.repeat(64)),
          {code: 'CheckpointReviewDenied'});
        const attached = await client.attach(run.ref);
        assert.deepEqual(await attached.status(), held);
        assert.equal(org.seen.length, traffic);
      } finally {await close();}
    }

    const withoutRead = join(dirname(hostInput.accountPath), 'review-account-without-run-read.json');
    const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
    const entries = account.entries.filter((entry: {entry_id: string}) => entry.entry_id !== 'run-read');
    assert.equal(entries.length, account.entries.length - 1);
    await writeFile(withoutRead, canonicalJson({...account, entries}), {mode: 0o600});
    const revoked = await open('https', {...hostInput, accountPath: withoutRead});
    try {
      await assert.rejects(revoked.client.reviewCheckpoint(checkpoint_cid), {code: 'CheckpointReviewDenied'});
    } finally {await revoked.close();}

    const approving = await open('https');
    let signed: readonly SignedCheckpointAnswer[];
    try {
      const checkpoint = await updateCheckpoint(approving.client, checkpoint_id, checkpoint_cid);
      const reply = await approving.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
      assert.equal(reply.results[0]?.status, 'committed');
      const active = await approving.client.attach(run.ref);
      const completed = await active.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
      assert.equal(completed.run_id, held.run_id);
      assert.equal(completed.status, 'succeeded');
      signed = reply.signed;
    } finally {await approving.close();}
    assert.equal(writes().length, 1);
    const traffic = org.seen.length;
    const cold = await open('local');
    try {
      const saved = await cold.client.attach(run.ref);
      assert.equal((await saved.status()).run_id, held.run_id);
      assert.deepEqual(await saved.result('answer').all(), [{id}]);
      assert.equal((await cold.client.resolveCheckpoints(signed)).results[0]?.status, 'duplicate');
      await assert.rejects(cold.client.reviewCheckpoint(checkpoint_cid), {code: 'CheckpointReviewDenied'});
      assert.equal(org.seen.length, traffic);
    } finally {await cold.close();}
  });

  test('adopted Salesforce Checkpoint listing and signing do not grant Review read access', async t => {
    const {held, open, org, signer} = await holdAdoptedSalesforceUpdate(t, 'salesforce-preview-default-deny');
    assert.ok(held.checkpoint);
    const {client, close} = await open('https');
    try {
      const traffic = org.seen.length;
      const checkpoint = await updateCheckpoint(client, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      for (const cid of [checkpoint.checkpointCid, 'sha256:' + '0'.repeat(64)]) {
        await assert.rejects(client.reviewCheckpoint(cid), {code: 'CheckpointReviewDenied'});
      }
      const answer = await client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
      assert.equal(answer.results[0]?.status, 'committed');
      assert.equal(org.seen.length, traffic);
    } finally {await close();}
  });

  test('a rejected Salesforce Effect Set writes nothing', async t => {
    const {directory, held, open, run, signer, writes} = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-rejected');
    assert.ok(held.checkpoint);
    const reviewing = await open();
    const checkpoint = await updateCheckpoint(reviewing.client,
      held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const answer = await reviewing.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
    assert.deepEqual(answer.results.map(result => result.status), ['committed']);
    assert.equal(writes().length, 0);
    await reviewing.close();

    const reopened = await open();
    const saved = await reopened.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const rejected = await saved.status();
    assert.ok(['failed', 'cancelled'].includes(rejected.status), JSON.stringify(rejected));
    const retry = await reopened.client.resolveCheckpoints(answer.signed);
    assert.deepEqual(retry.results.map(result => result.status), ['duplicate']);
    const conflict = await reopened.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
    assert.deepEqual(conflict.results, [{checkpointCid: checkpoint.checkpointCid,
      status: 'conflicting', reason: 'CheckpointResolutionConflict'}]);
    assert.deepEqual(await saved.status(), rejected);
    assert.equal(writes().length, 0);
    await reopened.close();
    await assertNoLegacyModelDatabases(directory);
  });

  for (const {initialTransport, coldTransport, withSource} of [
    {initialTransport: 'local', coldTransport: 'https', withSource: true},
    {initialTransport: 'https', coldTransport: 'local', withSource: true},
    {initialTransport: 'https', coldTransport: 'https', withSource: false},
  ] as const) {
    const input = withSource ? 'Source-backed' : 'Values';
    test(`an expired adopted Salesforce ${input} approval cancels the same Run without sending (${initialTransport})`, async t => {
      const options = {withSource, initialTransport, effectReviewReaders: [principal]};
      const fixture = await installAdoptedSalesforceUpdate(t, options);
      const {held, open, org, run, submissionRef, writes} = await holdAdoptedSalesforceUpdate(
        t, `salesforce-expired-${input}-${initialTransport}`, options, fixture);
      assert.ok(held.checkpoint);
      const entered = await open(initialTransport);
      const checkpoint = await updateCheckpoint(entered.client,
        held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      assert.equal((await entered.client.reviewCheckpoint(checkpoint)).artifactCid, checkpoint.reviewProjectionCid);
      await entered.close();
      const expiresAt = Date.parse(checkpoint.expiresAt);
      assert.ok(Number.isFinite(expiresAt) && expiresAt > Date.now());
      assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length,
        withSource ? 1 : 0);
      const requests = org.seen.length;
      t.mock.timers.enable({apis: ['Date'], now: expiresAt + 500});

      const reopened = await open(coldTransport);
      const found = await reopened.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const same = await reopened.client.attach(run.ref);
      assert.deepEqual(same.ref, run.ref);
      const state = await same.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'cancelled', JSON.stringify(state));
      assert.equal(state.result_available, false);
      assert.deepEqual((await reopened.client.checkpoints()).items, []);
      await assert.rejects(reopened.client.reviewCheckpoint(checkpoint),
        coldTransport === 'https' ? {code: 'CheckpointReviewUnavailable', status: 410}
          : {code: 'CheckpointReviewUnavailable'});
      await reopened.close();
      assert.deepEqual(writes(), []);
      assert.equal(org.seen.length, requests);
      await assertNoLegacyModelDatabases(fixture.directory);
    });
  }

  for (const [transport, action] of [
    ['https', 'reject'], ['local', 'cancel'], ['https', 'cancel'],
    ['local', 'cancelRequest'], ['https', 'cancelRequest'],
  ] as const) {
    test(`a waiting Source-backed Salesforce Effect keeps its cancelled Run after ${action} over ${transport}`, async t => {
      const options = {withSource: true, cancellation: true};
      const fixture = await installSourceGrantFixture(t, options);
      const before = await capturedPayloadFiles(fixture.directory);
      const {held, open, org, run, signer, submissionRef, writes} = await holdAdoptedSalesforceUpdate(
        t, `salesforce-waiting-source-${action}-${transport}`, options, fixture);
      assert.ok(held.checkpoint);
      assert.equal(held.control?.physical_stop, 'confirmed');
      fixture.assertReturnedSourceGrantsRetired();
      assert.notDeepEqual(await capturedPayloadFiles(fixture.directory), before);
      const providerRequests = org.seen.length;
      assert.equal(org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?')).length, 1);
      assert.deepEqual(writes(), []);

      const reviewing = await open(transport);
      const original = await reviewing.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const executionAttempts = await effectComputeAttempts(original);
      const checkpoint = await updateCheckpoint(reviewing.client,
        held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      if (action === 'cancel') {
        const accepted = await original.cancel();
        assert.equal(accepted.kind, 'accepted');
        assert.deepEqual(accepted.cancellation.ref, run.ref);
        assert.deepEqual(await original.lookupCancellation(accepted.cancellation.cancelRef),
          {kind: 'found', cancellation: accepted.cancellation});
      } else if (action === 'cancelRequest') {
        const accepted = await reviewing.client.cancelRequest(submittedReferenceId(submissionRef));
        assert.equal(accepted.kind, 'accepted');
        assert.deepEqual(accepted.ref, run.ref);
      } else {
        const answer = await reviewing.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
        assert.deepEqual(answer.results.map(result => result.status), ['committed']);
      }
      assert.equal((await original.wait({signal: AbortSignal.timeout(12_000)})).status, 'cancelled');
      await reviewing.close();
      assert.deepEqual(await capturedPayloadFiles(fixture.directory), before);

      const cold = await open(transport === 'local' ? 'https' : 'local');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.submissionRef, submissionRef);
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      const state = await restored.status();
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'cancelled');
      assert.equal(state.result_available, false);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await assert.rejects(restored.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual((await restored.explain()).execution_attempts, executionAttempts);
      await cold.close();
      assert.deepEqual(await capturedPayloadFiles(fixture.directory), before);
      assert.deepEqual(writes(), []);
      assert.equal(org.seen.length, providerRequests);
      fixture.assertReturnedSourceGrantsRetired();
    });
  }

  test('a committed Salesforce rejection survives damage to its encrypted review', async t => {
    const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true, initialTransport: 'https'});
    const {held, open, org, run, signer, writes} = await holdAdoptedSalesforceUpdate(
      t, 'salesforce-rejected-review-delete-refusal', {withSource: true}, fixture);
    assert.ok(held.checkpoint);
    const requests = org.seen.length;
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journal = join(fixture.directory, stateDirectory, journalDatabaseFile);
    const answering = await open('https');
    const checkpoint = await updateCheckpoint(answering.client, held.checkpoint.checkpoint_id,
      held.checkpoint.checkpoint_cid);
    let damaged = false;
    const execute = DatabaseSync.prototype.exec;
    // Damage only the selected review after the signed answer commits.
    const fault = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = execute.call(this, sql);
      if (damaged || sql !== 'COMMIT' || this.location('main') !== journal) return result;
      const saved = this.prepare(`SELECT json_extract(json_extract(CAST(body AS TEXT), '$.checkpoint'),
          '$.resolution_cid') AS resolution FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
        .get(run.ref.runDefinitionCid);
      if (typeof saved?.resolution !== 'string') return result;
      const changed = this.prepare(`UPDATE actql_records SET body = zeroblob(length(body))
        WHERE namespace = 'effect_continuation_custody' AND record_key = ?`).run(checkpoint.checkpointCid);
      assert.equal(Number(changed.changes), 1);
      damaged = true;
      return result;
    });
    try {
      const answer = await answering.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
      assert.deepEqual(answer.results.map(result => result.status), ['committed']);
      assert.ok(damaged);
      await answering.close();
    } finally {
      fault.mock.restore();
    }

    const reopened = await open('local');
    const original = await reopened.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.equal((await original.status()).status, 'cancelled');
    assert.deepEqual((await reopened.client.checkpoints()).items, []);
    assert.equal(writes().length, 0);
    assert.equal(org.seen.length, requests);
    await reopened.close();
  });

  for (const withSource of [false, true]) {
  test(`an approved Salesforce Effect Set resumes after a restart and publishes once${withSource ? ' with an adopted Source' : ''}`, async t => {
    const installed = await installAdoptedSalesforceUpdate(t, withSource
      ? {withSource, independentEffect: true}
      : {sourceProvider: {storedRecords: storedRecords.map(record => ({...record, Name: 'observed-before'}))}});
    if (withSource) {
      const {mapping, open, org} = installed;
      const first = await open();
      const before = org.seen.length;
      const acquisition = JSON.parse(readComputeEffectProgram(mapping.mappingRef));
      delete acquisition.stages[1].effects;
      const source = await first.client.run(JSON.stringify(acquisition), {
        format: 'json', submissionRef: first.client.newSubmission({nonce: 'coinstalled-salesforce-read'}),
      });
      assert.equal((await source.wait()).status, 'succeeded');
      assert.deepEqual(await source.result('updates').all(), expectedUpdates);
      const describe = ['GET', `/services/data/v62.0/sobjects/${resource}/describe`];
      const acquired = [describe, ['GET', '/services/data/v62.0/query']];
      const requestsSince = (count: number) => org.seen.slice(count).map(({method, path}) => [method, path?.split('?')[0]]);
      assert.deepEqual(requestsSince(before), acquired);
      const beforeRefusal = org.seen.length;
      const invalid = JSON.parse(readComputeEffectProgram(mapping.mappingRef));
      invalid.stages[1].effects.save.update.id = 'next_name';
      const invalidRef = first.client.newSubmission({nonce: 'invalid-acquired-effect-selectors'});
      const run = await first.client.run(JSON.stringify(invalid), {format: 'json', submissionRef: invalidRef});
      const failed = await run.wait();
      assert.equal(failed.status, 'failed');
      assert.equal(failed.terminal_error?.code, 'ACTQL_E_EFFECT_TARGET_REFUSED');
      await assert.rejects(run.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      const found = await first.client.lookupSubmission(invalidRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      // The computed selector requires the Source rows. Target Describe can
      // precede selector refusal, and no target record is read or written.
      assert.deepEqual(requestsSince(beforeRefusal), [...acquired, describe]);
      await first.close();
    }
    const sourceQueries = () => installed.org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length;
    const sourceQueriesBeforeEffect = sourceQueries();
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-restored', {observeRetirement: true}, installed);
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    const targetPath = (id: string) => `/services/data/v62.0/sobjects/${resource}/${id}`;
    const targets = ids.map(targetPath);
    const targetReads = (seen: typeof org.seen) =>
      seen.filter(({method, path}) => method === 'GET' && targets.includes(path ?? ''))
        .map(({path}) => path).sort();
    if (!withSource) assert.deepEqual(targetReads(org.seen), [...targets].sort());
    const signed = await stopAfterApproval(fixture);
    const second = await open();
    const original = await second.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.equal((await original.status()).run_id, held.run_id);
    assert.deepEqual(writes(), []);
    await original.reconcile();
    const terminal = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
    assert.equal(terminal.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, JSON.parse(body!)]), ids.map(id =>
      ['PATCH', targetPath(id), {Name: id}]));
    if (!withSource) {
      const firstWrite = org.seen.indexOf(writes()[0]!);
      assert.deepEqual(targetReads(org.seen.slice(0, firstWrite)), [...targets, ...targets].sort());
    }
    assert.deepEqual(await original.result('answer').all(), ids.map(id => ({id})));
    const providerRequests = org.seen.length;
    const repeated = await second.client.run(document, {format: 'json', submissionRef});
    assert.deepEqual(repeated.ref, run.ref);
    const replay = await second.client.resolveCheckpoints(signed);
    assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
    assert.equal(writes().length, 2);
    await second.close();

    const cold = await open();
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const state = await saved.status();
    assert.equal(state.run_id, terminal.run_id);
    assert.equal(state.revision, terminal.revision);
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(await saved.result('answer').all(), ids.map(id => ({id})));
    assert.equal(writes().length, 2);
    await cold.close();
    fixture.assertRetired!('succeeded');
    assert.equal(org.seen.length, providerRequests);
    assert.equal(sourceQueries(), sourceQueriesBeforeEffect);
    await assertNoLegacyModelDatabases(directory);
  });
  }

  for (const {title, nonce, options, applied} of [
    {title: 'a lost Salesforce UPDATE reply preserves the same Run without resending',
      nonce: 'salesforce-lost', options: {loseWriteReplyOnce: true}, applied: false},
    {title: 'an adopted Salesforce UPDATE applied before reply loss is never resent',
      nonce: 'update-lost-reply', options: {valuesIds: ['a00000000000001'], sourceProvider: {loseReplyAfterApply: [1]}},
      applied: true},
    {title: 'a lost first Salesforce UPDATE reply leaves the remaining Values row unsent',
      nonce: 'update-first-lost-reply', options: {sourceProvider: {loseReplyAfterApply: [1]}}, applied: true},
    {title: 'an adopted Salesforce UPDATE with HTTP 202 remains unresolved after reopening',
      nonce: 'update-http-accepted', options: {sourceProvider: {writeReplies: {1: {
        status: 202, body: {id: 'pending-operation'},
      }}}}, applied: false},
  ] satisfies {title: string; nonce: string; options: UpdateOptions; applied: boolean}[]) test(title, async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, nonce, options);
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    assert.ok(held.checkpoint);
    const expectedRecords = org.records()!.map(record =>
      applied && record.Id === ids[0] ? {...record, Name: ids[0]} : record);
    const executionAttempts = await heldEffectComputeAttempts(fixture, 'https', 'values');
    const signed = await stopAfterApproval(fixture);
    let providerRequests: number | undefined;
    for (let restart = 0; restart < 2; restart++) {
      const host = await open();
      const beforeReopen = org.seen.length;
      const original = await host.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      if (restart === 0) {
        // A lost transport reply can leave reconciliation unconfirmed at the
        // call boundary. Read the original Run to establish its durable state.
        await original.reconcile().catch((issue: {code?: string}) => {
          if (issue?.code !== 'RunStateObservationUnavailable') throw issue;
        });
      }
      const afterReconcile = org.seen.length;
      const state = await original.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.result_available, false);
      await assert.rejects(original.result('answer').all());
      assert.deepEqual((await original.explain()).execution_attempts, executionAttempts);
      const found = await host.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const duplicates = await host.client.resolveCheckpoints(signed);
      assert.deepEqual(duplicates.results.map(result => result.status), ['duplicate']);
      const repeated = await host.client.run(document, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      assert.deepEqual(writes().map(({method, path}) => [method, path]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`],
      ]);
      assert.deepEqual(org.records(), expectedRecords);
      await host.close();
      assert.equal(org.seen.length, afterReconcile);
      if (providerRequests !== undefined) {
        assert.equal(beforeReopen, providerRequests);
        assert.equal(org.seen.length, providerRequests);
      }
      providerRequests = org.seen.length;
    }
    await assertNoLegacyModelDatabases(directory);
  });

  for (const [transport, cancellation] of [
    ['local', 'run'], ['local', 'request'], ['https', 'run'], ['https', 'request'],
  ] as const) {
    test(`an approved Salesforce UPDATE can be cancelled by ${cancellation} on the approving Host (${transport})`,
      {timeout: 75_000}, async t => {
        const entered = Promise.withResolvers<void>();
        const returnRead = Promise.withResolvers<void>();
        let hold = false;
        const fixture = await holdAdoptedSalesforceUpdate(t,
          `salesforce-cancel-on-approval-host-${transport}-${cancellation}`, {
            cancellation: true, initialTransport: transport, observeRetirement: true,
            sourceProvider: {onTargetRead() {
              if (hold) {
                entered.resolve();
                return returnRead.promise;
              }
            }},
          });
        const {directory, held, hostInput, ids, open, org, run, signer, submissionRef, writes} = fixture;
        const host = await open(transport);
        const original = await host.client.attach(run.ref);
        assert.ok(held.checkpoint);
        const checkpoint = await updateCheckpoint(host.client,
          held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
        const signed = await signCheckpointAnswer(checkpoint, 'approved', signer);
        const traffic = org.seen.length;
        const stateBefore = org.records();
        const deadline = AbortSignal.timeout(30_000);
        const onTimeout = () => entered.reject(deadline.reason);
        deadline.addEventListener('abort', onTimeout, {once: true});
        hold = true;
        try {
          // The real target request runs under the approving Host's original claim.
          const [approval] = await Promise.all([
            host.client.resolveCheckpoints([signed]), entered.promise,
          ]);
          assert.deepEqual(approval.results.map(result => result.status), ['committed']);
          assert.deepEqual(writes(), []);
          if (cancellation === 'run') {
            const accepted = await original.cancel({signal: deadline});
            assert.equal(accepted.kind, 'accepted');
            assert.equal(accepted.cancellation.kind, 'accepted');
            assert.deepEqual(accepted.cancellation.ref, run.ref);
          } else {
            const accepted = await host.client.cancelRequest(submittedReferenceId(submissionRef), {signal: deadline});
            assert.equal(accepted.kind, 'accepted');
            assert.deepEqual(accepted.ref, run.ref);
          }
        } finally {
          deadline.removeEventListener('abort', onTimeout);
          returnRead.resolve();
        }
        const cancelled = await original.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(cancelled.run_id, held.run_id);
        assert.equal(cancelled.status, 'cancelled');
        assert.equal(cancelled.control?.revision, held.revision + 4);
        assert.equal(cancelled.control?.physical_stop, 'confirmed');
        assert.equal(cancelled.control?.cancellation_requested, true);
        assert.equal(cancelled.result_available, false);
        assert.deepEqual(await original.reconcile({signal: AbortSignal.timeout(30_000)}), cancelled);
        assert.deepEqual(await original.status(), cancelled);
        assert.deepEqual(writes(), []);
        assert.deepEqual(org.records(), stateBefore);
        assert.deepEqual(org.seen.slice(traffic).map(({method, path}) => [method, path]), [
          ['GET', `/services/data/v62.0/sobjects/${resource}/describe`],
          ['GET', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`],
        ]);
        await host.close();
        const cold = await open(transport);
        const restored = await cold.client.attach(run.ref);
        assert.deepEqual(restored.ref, run.ref);
        assert.deepEqual(await restored.status(), cancelled);
        assert.deepEqual(await restored.reconcile({signal: AbortSignal.timeout(30_000)}), cancelled);
        assert.deepEqual((await cold.client.resolveCheckpoints([signed])).results.map(result => result.status), ['duplicate']);
        await cold.close();
        await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
          transport: 'local', status: 'cancelled', result: 'answer', physicalStop: 'confirmed'});
        fixture.assertRetired!('cancelled');
        assert.equal(org.seen.length, traffic + 2);
        await assertNoLegacyModelDatabases(directory);
      });
  }

  for (const [transport, cancellation] of [
    ['local', 'run'], ['local', 'request'], ['https', 'run'], ['https', 'request'],
  ] as const) {
    test(`cancel by ${cancellation} while an earlier approval owns dispatch on the same Host over ${transport}`, async t => {
      const [firstId, cancelledId] = ['a00000000000001', 'a00000000000002'] as const;
      const entered = Promise.withResolvers<void>();
      const returnRead = Promise.withResolvers<void>();
      let hold = false;
      const options = {cancellation: true, initialTransport: transport,
        sourceProvider: {onTargetRead(id: string) {
          if (hold && id === firstId) {
            entered.resolve();
            return returnRead.promise;
          }
        }}};
      const installed = await installAdoptedSalesforceUpdate(t,
        {...options, storeObjects: 32});
      const first = await holdAdoptedSalesforceUpdate(t, `salesforce-first-in-batch-${transport}-${cancellation}`,
        {...options, valuesIds: [firstId]}, installed);
      const queued = await holdAdoptedSalesforceUpdate(t, `salesforce-cancel-in-batch-${transport}-${cancellation}`,
        {...options, valuesIds: [cancelledId]}, installed);
      const {directory, hostInput, open, org} = installed;
      const host = await open(transport);
      const original = await host.client.attach(queued.run.ref);
      assert.deepEqual(original.ref, queued.run.ref);
      assert.ok(first.held.checkpoint);
      assert.ok(queued.held.checkpoint);
      const firstCheckpoint = await updateCheckpoint(host.client,
        first.held.checkpoint.checkpoint_id, first.held.checkpoint.checkpoint_cid);
      const queuedCheckpoint = await updateCheckpoint(host.client,
        queued.held.checkpoint.checkpoint_id, queued.held.checkpoint.checkpoint_cid);
      const signed = await Promise.all([firstCheckpoint, queuedCheckpoint].map(checkpoint =>
        signCheckpointAnswer(checkpoint, 'approved', first.signer)));
      const traffic = org.seen.length;
      const deadline = AbortSignal.timeout(20_000);
      const onTimeout = () => entered.reject(deadline.reason);
      deadline.addEventListener('abort', onTimeout, {once: true});
      hold = true;
      let cancellationRevision: number | undefined;
      try {
        const [approval] = await Promise.all([host.client.resolveCheckpoints(signed), entered.promise]);
        assert.deepEqual(approval.results.map(({status}) => status), ['committed', 'committed']);
        const trafficAtFirstRead = org.seen.length;
        await assert.rejects(host.client.resolveCheckpoints(approval.signed, {signal: deadline}),
          {code: 'ResolutionUnknown', signed: approval.signed});
        assert.equal(org.seen.length, trafficAtFirstRead);
        assert.deepEqual(queued.writes(), []);
        const before = await original.status();
        assert.equal(before.status, 'resuming');
        assert.equal(before.control?.cancellation_requested, false);
        if (cancellation === 'run') {
          const accepted = await original.cancel({signal: deadline});
          assert.equal(accepted.kind, 'accepted');
          assert.equal(accepted.cancellation.kind, 'accepted');
          assert.deepEqual(accepted.cancellation.ref, queued.run.ref);
        } else {
          const accepted = await host.client.cancelRequest(submittedReferenceId(queued.submissionRef), {signal: deadline});
          assert.equal(accepted.kind, 'accepted');
          assert.deepEqual(accepted.ref, queued.run.ref);
        }
        const pending = await original.status();
        assert.equal(pending.run_id, queued.held.run_id);
        assert.equal(pending.status, 'resuming');
        assert.equal(pending.control?.cancellation_requested, true);
        assert.equal(pending.control?.physical_stop, 'unknown');
        assert.ok(before.control?.revision !== undefined && pending.control?.revision !== undefined);
        assert.equal(before.control.revision, queued.held.revision + 1);
        assert.equal(pending.control.revision, before.control.revision + 1);
        cancellationRevision = pending.control.revision;
        assert.deepEqual(org.seen.slice(traffic).map(({method, path}) => [method, path]), [
          ['GET', `/services/data/v62.0/sobjects/${resource}/describe`],
          ['GET', `/services/data/v62.0/sobjects/${resource}/${firstId}`],
        ]);
        assert.deepEqual(queued.writes(), []);
      } finally {
        deadline.removeEventListener('abort', onTimeout);
        returnRead.resolve();
      }

      const applied = await host.client.attach(first.run.ref);
      const finished = await applied.wait({until: 'terminal', signal: AbortSignal.timeout(12_000)});
      assert.equal(finished.status, 'succeeded');
      assert.equal(finished.run_id, first.held.run_id);
      assert.deepEqual(await applied.result('answer').all(), [{id: firstId}]);
      const cancelled = await original.wait({until: 'terminal', signal: AbortSignal.timeout(7_000)});
      assert.equal(cancelled.run_id, queued.held.run_id);
      assert.equal(cancelled.status, 'cancelled', JSON.stringify(cancelled));
      assert.equal(cancelled.result_available, false);
      assert.equal(cancelled.control?.physical_stop, 'confirmed');
      assert.equal(cancelled.control?.cancellation_requested, true);
      assert.ok(cancellationRevision !== undefined);
      assert.equal(cancelled.control?.revision, cancellationRevision + 1);
      assert.deepEqual(await original.status(), cancelled);
      assert.deepEqual(queued.writes().map(({method, path, body}) => [method, path, body]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${firstId}`, JSON.stringify({Name: firstId})],
      ]);
      assert.deepEqual(org.seen.slice(traffic).map(({method, path}) => [method, path]), [
        ['GET', `/services/data/v62.0/sobjects/${resource}/describe`],
        ['GET', `/services/data/v62.0/sobjects/${resource}/${firstId}`],
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${firstId}`],
      ]);
      const requests = org.seen.length;
      assert.deepEqual((await host.client.resolveCheckpoints(signed)).results.map(({status}) => status),
        ['duplicate', 'duplicate']);
      assert.equal(org.seen.length, requests);
      await host.close();
      await verifyColdUpdate({host: hostInput, ref: queued.run.ref, expectedRunId: queued.held.run_id,
        transport, status: 'cancelled', result: 'answer', physicalStop: 'confirmed'});
      assert.equal(org.seen.length, requests);
      await assertNoLegacyModelDatabases(directory);
    });
  }
}

async function assertRevokedSalesforceApproval(
    fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>,
    signed: Awaited<ReturnType<typeof stopAfterApproval>>, before: string[],
    entryId: 'salesforce-update' | 'salesforce-target-read' | 'salesforce-update-second', member: 0 | 1) {
  const {directory, members, hostInput, open, held, run, submissionRef, writes} = fixture;
  const records = members.map(({provider}) => provider.records());
  const initial = members.map(({provider}) => provider.seen.length);
  const traffic = () => members.map(({provider}, i) =>
    provider.seen.slice(initial[i]).map(({method, path}) => [method, path]));
  const expected = members.map((_, i) => i < member
    ? [['GET', `/services/data/v62.0/sobjects/${resource}/describe`]] : []);
  const credentials = fixture.credentialRequests();
  const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
  const revoked = account.entries.find((entry: {entry_id: string}) => entry.entry_id === entryId);
  assert.equal(revoked?.outcome, entryId === 'salesforce-target-read' ? 'allow' : 'delegate');
  assert.deepEqual(revoked.connection.any_of, [`salesforce:${members[member].provider.orgId}`]);
  revoked.outcome = 'deny';
  const accountPath = join(directory, 'revoked-account.json');
  await writeFile(accountPath, canonicalJson(account), {mode: 0o600});
  const current = {...hostInput, accountPath};

  const resumed = await open('https', current);
  const original = await resumed.client.attach(run.ref);
  assert.deepEqual(original.ref, run.ref);
  const failed = await original.reconcile({signal: AbortSignal.timeout(12_000)});
  assert.equal(failed.run_id, held.run_id);
  assert.equal(failed.status, 'failed');
  assert.equal(failed.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
  assert.equal(failed.control?.physical_stop, 'confirmed');
  assert.equal(failed.result_available, false);
  assert.deepEqual(await original.status(), failed);
  assert.deepEqual((await resumed.client.checkpoints()).items, []);
  assert.deepEqual(traffic(), expected);
  assert.deepEqual(writes(), []);
  await resumed.close();
  assert.deepEqual(await capturedPayloadFiles(directory), before);

  const cold = await open('https', current);
  const found = await cold.client.lookupSubmission(submissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.admission.ref, run.ref);
  const restored = await cold.client.attach(run.ref);
  assert.deepEqual(await restored.status(), failed);
  assert.deepEqual(await restored.reconcile(), failed);
  await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(item => item.status), ['duplicate']);
  await cold.close();
  fixture.assertRetired!('failed');
  assert.deepEqual(await capturedPayloadFiles(directory), before);
  assert.deepEqual(traffic(), expected);
  assert.deepEqual(writes(), []);
  assert.deepEqual(members.map(({provider}) => provider.records()), records);
  assert.equal(fixture.credentialRequests(), credentials + member);
}

async function holdComposedSalesforceApproval(t: TestContext, transport: Transport, nativeEntry = false,
    sourceProvider?: UpdateOptions['sourceProvider']) {
  const rows = [{left: 'left-original', right: 'right-original'}];
  const installed = await installAdoptedSalesforceUpdate(t, {
    create: 'two-sites', effectReviewReaders: [principal], distinctCliAliases: nativeEntry, sourceProvider,
  });
  const {members, directory, open} = installed;
  assert.equal(members.length, 2);
  const [first, second] = members;
  assert.notEqual(first.provider.orgId, second.provider.orgId);
  assert.notEqual(first.mapping.mappingRef, second.mapping.mappingRef);
  const targets = members.map(({connectorId}) => `connector://${connectorId}/${resource}`);
  const effects = Object.fromEntries(members.map(({mapping}, index) => [`save_${index}`,
    {create: {target: targets[index], mapping: mapping.mappingRef, from: {result: 'rows'}}}]));
  const program = effectProgram(effects, rows, {
    left: {type: 'string', nullable: false}, right: {type: 'string', nullable: false},
  });
  const traffic = () => members.map(({provider}) => provider.seen.length);
  const published = traffic();
  const checking = await open(transport);
  try {
    const checked = await checking.client.check(program, {kind: 'program', scope: 'bound_input'});
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  } finally {await checking.close();}
  assert.deepEqual(traffic(), published);
  assert.equal(installed.credentialRequests(), 0);
  const before = await capturedPayloadFiles(directory);
  const staging = join(dirname(directory), 'composed-native-input');
  const cli = nativeEntry ? await stageSalesforceLocalCli(directory,
    members.map(member => join(installed.configurationDirectory, member.installation.site_file)), staging) : undefined;
  const nativeSubmit = cli === undefined ? undefined : (document: string) =>
    submitSalesforceQueryEffectThroughCli(installed.hostInput, staging, document, cli,
      {reviewDenied: false, nonce: 'salesforce-composed-effect'});
  const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-composed-effect', {
    initialTransport: transport, observeRetirement: true,
    valuesProgram: () => JSON.stringify(program),
  }, installed, nativeSubmit);
  const {held, writes} = fixture;
  assert.ok(held.checkpoint);
  const review = await open(transport);
  const wire = await originalUpdateReview(review.client, held);
  await review.close();
  const projection = JSON.parse(Buffer.from(wire, 'base64').toString('utf8'));
  assert.deepEqual(projection.displayed_scope.effects.map((member: {target: string}) => member.target), targets);
  assert.deepEqual(projection.displayed_rows.map((row: {after: {value: unknown}}) => row.after.value), [
    {External_Key__c: 'left-original', Name: 'left-original'},
    {External_Key__c: 'right-original', Name: 'right-original'},
  ]);
  const journal = () => readSourceJournal(directory, db => {
    const bodies = (namespace: string) => db.prepare('SELECT body FROM actql_records WHERE namespace = ? ORDER BY record_key')
      .all(namespace).map(row => Buffer.from(row.body as Uint8Array).toString('utf8'));
    const runs = bodies('client_runs');
    assert.equal(runs.length, 1);
    const current = JSON.parse(JSON.parse(runs[0]!).checkpoint);
    assert.equal(JSON.parse(current.state).run_id, held.run_id);
    const preview = bodies('effect_preview_custody');
    return {checkpoint: current.checkpoint, preview, verified: current.verified_wire,
      receipts: bodies('client_effect_row_receipt').map(body => JSON.parse(body))};
  });
  const original = journal();
  assert.equal(original.preview.length, 1);
  assert.equal(JSON.parse(original.checkpoint).checkpoint_cid, held.checkpoint.checkpoint_cid);
  assert.equal(JSON.parse(original.checkpoint).review_projection_cid, projection.review_projection_cid);
  assert.deepEqual(original.receipts, []);
  assert.deepEqual(writes(), []);
  const signed = await stopAfterApproval(fixture);
  assert.equal(signed.length, 1);
  const approved = journal();
  assert.ok(approved.verified);
  assert.deepEqual(approved, {...original, verified: approved.verified});
  return {fixture, rows, traffic, journal, approved, signed, projection, before, cli, staging};
}

export function registerSalesforceRecoveryTests() {
  for (const entry of ['CLI', 'SDK'] as const) {
    test(`a returned unresolved Salesforce CREATE allows only the other member to write via ${entry} reconcile`,
      {timeout: 35_000, skip: entry === 'CLI' && !process.env.ACTQL_TEST_NATIVE_LOCAL_CLI}, async t => {
        const {fixture, cli, staging, journal, projection} = await holdComposedSalesforceApproval(t, 'local',
          entry === 'CLI', {rateLimitWriteOnce: true});
        const {directory, hostInput, members, held, run, open, submissionRef} = fixture;
        const effectNames = ['save_0'];
        const posts = () => members.map(({provider}) =>
          provider.seen.filter(({method}) => method === 'POST').map(({body}) => JSON.parse(body!)));
        assert.deepEqual(posts(), [[], []]);
        assert.deepEqual(journal().receipts, []);
        const assertUnresolved = (state: RunState) => {
          assert.equal(state.run_id, held.run_id);
          assert.equal(state.status, 'needs_reconciliation');
          assert.deepEqual(state.next_action, {kind: 'reconcile', effects: effectNames});
          assert.equal(state.control?.physical_stop, 'confirmed');
          assert.equal(state.result_available, false);
        };
        const refFile = 'reconcile-run.json';
        if (cli) await writeFile(join(staging, refFile), JSON.stringify(run.ref), {flag: 'wx'});
        const cliObservation = async (...args: string[]) => {
          assert(cli);
          const child = cli.run(...args, '--json');
          const pid = child.child.pid;
          assert(pid !== undefined && Number.isSafeInteger(pid));
          const {stdout} = await child;
          return {state: JSON.parse(stdout) as RunState, pid};
        };
        let application: {pid: number; state: RunState};
        if (entry === 'CLI') {
          application = await cliObservation('reconcile', '--ref-file', refFile);
        } else {
          const host = await open('local');
          try {
            const original = await host.client.attach(run.ref);
            assert.deepEqual(original.ref, run.ref);
            const reconciled = await original.reconcile({signal: AbortSignal.timeout(12_000)});
            const recorded = await original.status();
            assert.deepEqual(recorded, reconciled);
            application = {pid: process.pid, state: recorded};
          } finally {await host.close();}
        }
        assertUnresolved(application.state);
        const originalPosts = [
          [{External_Key__c: 'left-original', Name: 'left-original'}],
          [{External_Key__c: 'right-original', Name: 'right-original'}],
        ];
        assert.deepEqual(posts(), originalPosts);
        const receipts = journal().receipts;
        assert.equal(receipts.length, 1);
        const [receipt] = receipts;
        assert.equal(projection.displayed_rows[1].effect_id, 'save_1');
        assert.equal(receipt.effect_preview_cid, projection.effect_preview_cid);
        assert.equal(receipt.row_preview_cid, projection.displayed_rows[1].row_preview_cid);
        const effectEvidence = () => readSourceJournal(directory, db => {
          assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'")
            .get()?.count, 0);
          return db.prepare(`SELECT record_key AS key,
              json_extract(CAST(body AS TEXT), '$.self_cid') AS cid,
              json_extract(CAST(body AS TEXT), '$.state') AS state,
              json_extract(CAST(body AS TEXT), '$.attempt_sequence') AS attempt,
              json_extract(CAST(body AS TEXT), '$.outcome_receipt_cid') AS receipt
            FROM actql_records WHERE namespace = 'client_effect_ledger_entries' ORDER BY record_key`).all();
        });
        const originalEvidence = effectEvidence();
        const attempted = originalEvidence.filter(row => row.state !== 'prepared');
        assert.deepEqual(attempted.map(row => row.state).sort(), ['applied', 'dispatching', 'dispatching', 'unknown']);
        assert(attempted.every(row => row.attempt === 1));
        const unknown = attempted.find(row => row.state === 'unknown');
        assert(unknown);
        assert.equal(unknown.receipt, null);
        assert.equal(attempted.find(row => row.state === 'applied')?.receipt, receipt.receipt_cid);
        const secondDispatch = attempted.find(row => row.cid === receipt.dispatch_entry_cid);
        assert.equal(secondDispatch?.state, 'dispatching');
        // The companion key links each append to the preceding global ledger
        // entry. The sibling dispatch must follow the first durable Unknown.
        const byCid = new Map(originalEvidence.map(row => [row.cid, row]));
        let previous: (typeof originalEvidence)[number] | undefined = secondDispatch;
        for (let index = 0; previous && previous.cid !== unknown.cid && index < originalEvidence.length; index++) {
          assert(typeof previous.key === 'string');
          const parent = previous.key.split('/').at(-1);
          assert(parent);
          previous = byCid.get(parent);
        }
        assert.equal(previous?.cid, unknown.cid);
        if (entry === 'CLI') {
          const cold = await cliObservation('reconcile', '--ref-file', refFile);
          assert.notEqual(cold.pid, application.pid);
          assertUnresolved(cold.state);
          assertUnresolved((await cliObservation('status', held.run_id)).state);
        } else {
          assert.notEqual(await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
            transport: 'local', status: 'needs_reconciliation', result: 'answer', physicalStop: 'confirmed',
            unresolvedEffect: {submissionRef, recordedState: application.state, effectNames}}), application.pid);
        }
        assert.deepEqual(posts(), originalPosts);
        assert.deepEqual(journal().receipts, receipts);
        assert.deepEqual(effectEvidence(), originalEvidence);
      });
  }

  test("a cold Salesforce approval rejects another member's adopted Site before either CREATE", {timeout: 35_000}, async t => {
    const {fixture, traffic, journal, approved} = await holdComposedSalesforceApproval(t, 'local');
    const {members: [first, second], configurationDirectory, open, writes, credentialRequests} = fixture;
    const before = traffic();
    const uses = credentialRequests();
    const left = join(configurationDirectory, first.installation.site_file);
    const right = join(configurationDirectory, second.installation.site_file);
    assert.notDeepEqual(await readFile(left), await readFile(right));
    await writeFile(right, await readFile(left));
    await assert.rejects(open('https'), {code: 'LocalHostOpeningUnavailable'});
    assert.equal(credentialRequests(), uses);
    assert.deepEqual(traffic(), before);
    assert.deepEqual(writes(), []);
    assert.deepEqual(journal(), approved);
  });

  test('a cold Salesforce approval rejects revocation at the second organization before either CREATE', {timeout: 35_000}, async t => {
    const {fixture, signed, before} = await holdComposedSalesforceApproval(t, 'https');
    assert.notDeepEqual(await capturedPayloadFiles(fixture.directory), before);
    await assertRevokedSalesforceApproval(fixture, signed, before, 'salesforce-update-second', 1);
  });

  for (const transport of ['local', 'https'] as const) {
    const name = `a cold Salesforce approval sends only the unsent CREATE to its original organization after ${transport} receipt`;
    test(name, {timeout: 35_000}, async t => {
      const nativeEntry = transport === 'local' && process.env.ACTQL_TEST_SALESFORCE_COMPOSED_NATIVE_ENTRY === '1';
      const {fixture, rows, traffic, journal, approved, signed, projection} =
        await holdComposedSalesforceApproval(t, transport, nativeEntry);
      const {directory, members, hostInput, run, held, open} = fixture;
      const mark = join(dirname(directory), 'composed-create.lease-expiry');
      await stopAtUpdateReceipt(transport, {host: hostInput, ref: run.ref, at: 'typed-receipt', mark,
        response: {status: 201, body: '{"id":"a00123456789011","success":true,"errors":[]}'}});
      const posts = () => members.map(({provider}) => provider.seen.filter(({method}) => method === 'POST').map(({body}) => body));
      const left = '{"External_Key__c":"left-original","Name":"left-original"}';
      const right = '{"External_Key__c":"right-original","Name":"right-original"}';
      assert.deepEqual(posts(), [[left], []]);
      const partial = journal();
      assert.equal(partial.receipts.length, 1);
      assert.deepEqual(partial, {...approved, receipts: partial.receipts});
      assert.equal(partial.receipts[0].effect_preview_cid, projection.effect_preview_cid);
      const expiry = Number(await readFile(mark, 'utf8'));
      assert.ok(Number.isSafeInteger(expiry));
      t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
      const resumed = await open(transport === 'local' ? 'https' : 'local');
      const saved = await resumed.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      await saved.reconcile({signal: AbortSignal.timeout(12_000)});
      const state = await saved.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.deepEqual(await saved.result('answer').all(), rows);
      assert.deepEqual((await resumed.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
      await resumed.close();
      const complete = journal();
      assert.equal(complete.receipts.length, 2);
      // Closing an acknowledged successful application can retire the exact
      // Preview. If maintenance is deferred, only the original may remain
      // until the cold observation below.
      if (complete.preview.length === 0) fixture.assertRetired!('succeeded');
      else assert.deepEqual(complete.preview, approved.preview);
      assert.deepEqual(complete, {...approved, receipts: complete.receipts, preview: complete.preview});
      assert.ok(complete.receipts.some(item => item.receipt_cid === partial.receipts[0].receipt_cid));
      assert.deepEqual(complete.receipts.map(item => item.effect_preview_cid),
        [projection.effect_preview_cid, projection.effect_preview_cid]);
      assert.notEqual(complete.receipts[0].effect_member_preview_cid, complete.receipts[1].effect_member_preview_cid);
      assert.deepEqual(posts(), [[left], [right]]);
      const after = traffic();
      assert.notEqual(await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport, status: 'succeeded', result: 'answer', rows, physicalStop: 'confirmed', resumedAt: expiry + 1}), process.pid);
      assert.deepEqual(journal(), {...complete, preview: []});
      fixture.assertRetired!('succeeded');
      assert.deepEqual(traffic(), after);
      assert.deepEqual(posts(), [[left], [right]]);
    });
  }

  for (const [transport, cancellation] of [
    ['local', 'run'], ['local', 'request'], ['https', 'run'], ['https', 'request'],
  ] as const) {
    test(`cancel by ${cancellation} settles an approved Salesforce UPDATE on cold reopen before any PATCH over ${transport}`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-approved-cancel-${cancellation}-${transport}`,
        {cancellation: true, initialTransport: transport});
      const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const traffic = org.seen.length;
      const signed = await stopAfterApproval(fixture);
      const active = await open(transport);
      const original = await active.client.attach(run.ref);
      if (cancellation === 'run') {
        const accepted = await original.cancel();
        assert.equal(accepted.kind, 'accepted');
        assert.equal(accepted.cancellation.kind, 'accepted');
        assert.deepEqual(accepted.cancellation.ref, run.ref);
        assert.deepEqual(await original.lookupCancellation(accepted.cancellation.cancelRef),
          {kind: 'found', cancellation: accepted.cancellation});
      } else {
        const accepted = await active.client.cancelRequest(submittedReferenceId(submissionRef));
        assert.equal(accepted.kind, 'accepted');
        assert.deepEqual(accepted.ref, run.ref);
      }
      const before = await original.status();
      assert.equal(before.status, 'resuming');
      assert.equal(before.control?.cancellation_requested, true);
      assert.equal(before.control?.physical_stop, 'unknown');
      await active.close();

      const readOnlyAccountPath = transport === 'local' ? join(directory, 'read-only-account.json') : undefined;
      if (readOnlyAccountPath !== undefined) {
        const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
        const resolve = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'reviewer-run');
        assert.equal(resolve?.outcome, 'allow');
        resolve.outcome = 'deny';
        await writeFile(readOnlyAccountPath, canonicalJson(account), {mode: 0o600});
        const readOnly = await open('https', {...hostInput, accountPath: readOnlyAccountPath});
        const observed = await readOnly.client.attach(run.ref);
        assert.deepEqual(await observed.status(), before);
        await readOnly.close();
      }

      const cold = await open(transport === 'local' ? 'https' : 'local');
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      assert.equal((await restored.status()).status, 'cancelled');
      const cancelled = await restored.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(cancelled.run_id, held.run_id);
      assert.equal(cancelled.status, 'cancelled');
      assert.equal(cancelled.result_available, false);
      assert.equal(cancelled.control?.cancellation_requested, true);
      assert.equal(cancelled.control?.physical_stop, 'confirmed');
      assert.ok(before.control?.revision !== undefined);
      assert.equal(cancelled.control?.revision, before.control.revision + 1);
      assert.deepEqual(await restored.status(), cancelled);
      assert.deepEqual(await restored.reconcile(), cancelled);
      assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
      await cold.close();
      if (readOnlyAccountPath !== undefined) {
        const readOnly = await open('https', {...hostInput, accountPath: readOnlyAccountPath});
        const observed = await readOnly.client.attach(run.ref);
        assert.deepEqual(observed.ref, run.ref);
        assert.deepEqual(await observed.status(), cancelled);
        await readOnly.close();
      }
      assert.deepEqual(writes(), []);
      assert.equal(org.seen.length, traffic);
      await assertNoLegacyModelDatabases(directory);
    });

    test(`cancel by ${cancellation} fences the remaining Salesforce UPDATE after the first PATCH over ${transport}`, async t => {
      const firstWrite = Promise.withResolvers<() => void>();
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-cancel-${cancellation}-${transport}`, {
        cancellation: true, initialTransport: transport,
        sourceProvider: {holdWrites: [1], onHeldWrite(sequence, loseReply) {
          assert.equal(sequence, 1);
          firstWrite.resolve(loseReply);
        }},
      });
      const {open, run, writes, submissionRef} = fixture;
      await stopAfterApproval(fixture);
      const active = await open(transport);
      const original = await active.client.attach(run.ref);
      const deadline = AbortSignal.timeout(12_000);
      const onTimeout = () => firstWrite.reject(deadline.reason);
      deadline.addEventListener('abort', onTimeout, {once: true});
      const completing = original.reconcile({signal: deadline}).then(value => ({value}), issue => ({issue}));
      const loseReply = await Promise.race([
        firstWrite.promise,
        completing.then(outcome => {
          if ('issue' in outcome) throw outcome.issue;
          throw new Error('UPDATE reconciled before reaching its first provider request');
        }),
      ]);
      try {
        assert.equal(writes().length, 1);
        assert.deepEqual((await active.client.checkpoints()).items, []);
        if (cancellation === 'run') {
          const receipt = await original.cancel({signal: deadline});
          assert.equal(receipt.kind, 'accepted');
          assert.deepEqual(await original.lookupCancellation(receipt.cancellation.cancelRef),
            {kind: 'found', cancellation: receipt.cancellation});
        } else {
          const receipt = await active.client.cancelRequest(submittedReferenceId(submissionRef), {signal: deadline});
          assert.equal(receipt.kind, 'accepted');
          assert.deepEqual(receipt.ref, run.ref);
        }
        assert.equal((await original.status()).control?.cancellation_requested, true);
      } finally {
        deadline.removeEventListener('abort', onTimeout);
        loseReply();
        await completing;
      }
      assert.equal((await original.wait({signal: deadline})).status, 'needs_reconciliation');
      await active.close();
      const cold = await open(transport === 'local' ? 'https' : 'local');
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      const observed = await saved.status();
      assert.equal(observed.status, 'needs_reconciliation');
      assert.equal(observed.control?.cancellation_requested, true);
      assert.equal((await saved.reconcile()).status, 'needs_reconciliation');
      assert.equal(writes().length, 1);
      await cold.close();
    });
  }

  test('a Salesforce UPDATE interrupted after Dispatching COMMIT reconciles without resending', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-dispatching-crash', {withSource: true});
    const {directory, document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'dispatching.lease-expiry');
    await withStoppedUpdateHost({host: hostInput, ref: run.ref, at: 'dispatching', mark}, async client => {
      const original = await client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      await assert.rejects(original.reconcile());
    });
    assert.deepEqual(writes(), []);
    assert.deepEqual(org.records(), storedRecords);

    const expiry = Number(await readFile(mark, 'utf8'));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const signal = AbortSignal.timeout(12_000);
    const state = await original.reconcile({signal});
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.result_available, false);
    await assert.rejects(original.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const lookup = await resumed.client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    assert.deepEqual((await resumed.client.run(document, {format: 'json', submissionRef})).ref, run.ref);
    const duplicate = await resumed.client.resolveCheckpoints(signed);
    assert.deepEqual(duplicate.results.map(result => result.status), ['duplicate']);
    await resumed.close();

    const traffic = org.seen.length;
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'https', status: 'needs_reconciliation'});
    assert.equal(org.seen.length, traffic);
    assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length, 1);
    assert.deepEqual(writes(), []);
    assert.deepEqual(org.records(), storedRecords);
  });

  test('a Salesforce UPDATE with an unobserved dispatch and a changed unsent target stays uncertain', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-unknown-stale-target',
      {withSource: true, sourceProgram: {onItemFailure: 'continue'}});
    const {directory, held, hostInput, open, org, run, writes} = fixture;
    const captured = await capturedPayloadFiles(directory);
    assert.ok(captured.length > 0);
    const signed = await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'unknown-stale-target.lease-expiry');
    await stopAtUpdateReceipt('https', {host: hostInput, ref: run.ref, at: 'dispatching', mark});
    assert.deepEqual(writes(), []);

    // The Source filters out record-2. The first row's recorded dispatch has
    // no response; the surviving target for record-3 is no longer approved.
    const first = '/services/data/v62.0/sobjects/' + resource + '/a00000000000001';
    const remaining = '/services/data/v62.0/sobjects/' + resource + '/a00000000000003';
    org.setRecord('a00000000000003', {Name: 'changed-while-stopped'});
    const expiry = Number(await readFile(mark, 'utf8'));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
    const traffic = org.seen.length;
    const resumed = await open('https');
    const original = await resumed.client.attach(run.ref);
    const state = await original.reconcile({signal: AbortSignal.timeout(12_000)});
    assert.deepEqual(original.ref, run.ref);
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.result_available, false);
    await assert.rejects(original.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const reads = org.seen.slice(traffic);
    assert.equal(reads.filter(({method, path}) => method === 'GET' && path === remaining).length, 1);
    assert.ok(reads.every(({path}) => path !== first));
    assert.deepEqual(writes(), []);
    assert.deepEqual((await resumed.client.resolveCheckpoints(signed)).results.map(result => result.status),
      ['duplicate']);
    await resumed.close();

    const afterRefusal = org.seen.length;
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'needs_reconciliation'});
    assert.deepEqual((await capturedPayloadFiles(directory)).filter(name => captured.includes(name)), captured);
    assert.equal(org.seen.length, afterRefusal);
    assert.deepEqual(writes(), []);
  });

  for (const {at, transport, afterApprovalDeadline} of [
    {at: 'raw-response', transport: 'https', afterApprovalDeadline: false},
    {at: 'typed-receipt', transport: 'https', afterApprovalDeadline: false},
    {at: 'typed-receipt', transport: 'local', afterApprovalDeadline: false},
    {at: 'typed-receipt', transport: 'https', afterApprovalDeadline: true},
  ] as const) {
    const deadline = afterApprovalDeadline ? ', past the approval and Result deadlines' : '';
    test(`a saved Salesforce ${at} resumes only the unsent UPDATE row (${transport}${deadline})`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-restore-${at}`, {initialTransport: transport});
      const {directory, held, hostInput, ids, open, org, run, writes} = fixture;
      const executionAttempts = await heldEffectComputeAttempts(fixture, transport, 'values');
      let approvalDeadline: number | undefined;
      if (afterApprovalDeadline) {
        assert.ok(held.checkpoint);
        const reviewer = await open(transport);
        const checkpoint = await updateCheckpoint(reviewer.client,
          held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
        approvalDeadline = Date.parse(checkpoint.expiresAt);
        assert.ok(approvalDeadline > Date.now());
        await reviewer.close();
      }
      const signed = await stopAfterApproval(fixture);
      const mark = join(dirname(directory), `${at}.lease-expiry`);
      await stopAtUpdateReceipt(transport, {host: hostInput, ref: run.ref, at, mark});
      const expectedWrites = ids.map(id => ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`,
        JSON.stringify({Name: id})]);
      const writeLog = () => writes().map(({method, path, body}) => [method, path, body]);
      assert.deepEqual(writeLog(), [expectedWrites[0]]);
      assert.deepEqual(org.records()!.map(({Name}) => Name), [ids[0], 'record-2', 'record-3']);
      const expiry = Number(await readFile(mark, 'utf8'));
      const keepOriginalHost = transport === 'local';
      if (keepOriginalHost) t.mock.timers.enable({apis: ['Date'], now: expiry - 1});
      const beforeExpiry = org.seen.length;
      const waiting = await open(transport);
      const originalBeforeExpiry = await waiting.client.attach(run.ref);
      assert.deepEqual(originalBeforeExpiry.ref, run.ref);
      assert.equal((await originalBeforeExpiry.status()).status, 'resuming');
      assert.deepEqual(writeLog(), [expectedWrites[0]]);

      const afterExpiry = Math.max(expiry, approvalDeadline ?? expiry) + 1;
      if (keepOriginalHost) {
        await assert.rejects(originalBeforeExpiry.reconcile({signal: AbortSignal.timeout(10_000)}),
          {code: 'RunStateObservationUnavailable'});
        assert.equal((await originalBeforeExpiry.status()).status, 'resuming');
        assert.deepEqual(writeLog(), [expectedWrites[0]]);
        assert.equal(org.seen.length, beforeExpiry);
        t.mock.timers.setTime(afterExpiry);
      } else {
        await waiting.close();
        t.mock.timers.enable({apis: ['Date'], now: afterExpiry});
      }
      if (approvalDeadline !== undefined) assert.ok(Date.now() > approvalDeadline);
      const alreadySent = org.seen.length;
      const resumed = keepOriginalHost ? waiting : await open(transport);
      const original = keepOriginalHost ? originalBeforeExpiry : await resumed.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const reconciled = await original.reconcile();
      assert.equal(reconciled.run_id, held.run_id);
      assert.equal(reconciled.status, 'succeeded');
      const state = await original.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      async function verifyResult(run: Awaited<ReturnType<UpdateClient['attach']>>, status: RunState) {
        if (afterApprovalDeadline) {
          assert.equal(status.result_availability?.answer?.reason, 'retention_expired');
          await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        } else {
          assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
        }
      }
      await verifyResult(original, state);
      assert.deepEqual(writeLog(), expectedWrites);
      assert.ok(org.seen.slice(alreadySent).every(({path}) => !path?.endsWith('/' + ids[0])));
      assert.deepEqual(org.records()!.map(({Name}) => Name), [...ids, 'record-3']);
      const replay = await resumed.client.resolveCheckpoints(signed);
      assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
      await resumed.close();

      const traffic = org.seen.length;
      const cold = await open(transport === 'local' ? 'https' : 'local');
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      assert.deepEqual(await restored.status(), state);
      await verifyResult(restored, state);
      assert.deepEqual((await restored.explain()).execution_attempts, executionAttempts);
      await cold.close();
      assert.equal(org.seen.length, traffic);
      await assertNoLegacyModelDatabases(directory);
    });
  }

  for (const transport of ['local', 'https'] as const) {
    test(`a nullable Salesforce assignment is refused before admission (${transport})`, async t => {
      const {mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
        effectFields: typedSalesforceUpdateFields,
        sourceProvider: {numberFields: true, temporalFields: true, patchFields: typedSalesforceUpdateFields,
          storedRecords: typedSalesforceUpdateRecords.map(record => ({...record}))},
      });
      const {client, close} = await open(transport);
      const program = (name: string | null) => typedSalesforceUpdateProgram(mapping.mappingRef, [
        {id: 'a00000000000001', amount: '1.00', at: '2024-06-01T09:30:00.000Z', name},
      ], name === null);
      const traffic = org.seen.length;
      const submissionRef = client.newSubmission({nonce: 'salesforce-nullable-assignment'});
      await assert.rejects(client.run(program(null), {format: 'json', submissionRef}), error => {
        assert.ok(error instanceof Error && 'code' in error);
        assert.equal(error.code, 'SubmissionNotAccepted');
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'not_accepted');
        assert.deepEqual(outcome.problem, {code: 'ClientProgramRejected', classification: 'operation_failed'});
        assert.deepEqual(outcome.submissionRef, submissionRef);
        return true;
      });
      const refused = await client.lookupSubmission(submissionRef);
      assert.equal(refused.kind, 'not_accepted');
      assert.deepEqual(refused.problem, {code: 'ClientProgramRejected', classification: 'operation_failed'});
      assert.deepEqual((await client.checkpoints()).items, []);
      assert.equal(org.seen.length, traffic);
      await close();

      const cold = await open(transport === 'local' ? 'https' : 'local');
      assert.deepEqual(await cold.client.lookupSubmission(submissionRef), refused);
      assert.equal(org.seen.length, traffic);
      const validRef = cold.client.newSubmission({nonce: 'salesforce-required-assignment'});
      const accepted = await cold.client.run(program('one'), {format: 'json', submissionRef: validRef});
      const held = await accepted.status();
      assert.equal(held.status, 'waiting_checkpoint');
      const found = await cold.client.lookupSubmission(validRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, accepted.ref);
      assert.equal(org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST').length, 0);
      await cold.close();
    });
  }

  for (const {damage, withSource, transport, result} of [
    {damage: 'missing', withSource: false, transport: 'local', result: 'answer'},
    {damage: 'altered', withSource: false, transport: 'https', result: 'answer'},
    {damage: 'missing', withSource: true, transport: 'local', result: 'updates'},
    {damage: 'altered', withSource: true, transport: 'https', result: 'updates'},
  ] as const) {
    const origin = withSource ? 'Source' : 'Values';
    test(`an unsent Salesforce ${origin} UPDATE fails when its retained input is ${damage} (${transport})`, async t => {
      const options = {withSource, initialTransport: transport, independentEffect: withSource};
      const installed = await installAdoptedSalesforceUpdate(t, options);
      const healthyRows = [{id: 'unrelated-result'}];
      let healthy: {ref: RunReference; runId: string} | undefined;
      if (withSource) {
        const {client, close} = await installed.open(transport);
        const program = JSON.parse(salesforceValuesUpdateDocument(installed.mapping.mappingRef, ['unrelated-result']));
        delete program.stages[0].effects;
        const accepted = await client.run(JSON.stringify(program), {format: 'json',
          submissionRef: client.newSubmission({nonce: `salesforce-unrelated-result-before-${damage}`})});
        const ready = await accepted.wait({signal: AbortSignal.timeout(12_000)});
        assert.equal(ready.status, 'succeeded', JSON.stringify(ready));
        assert.deepEqual(await accepted.result('answer').all(), healthyRows);
        healthy = {ref: accepted.ref, runId: ready.run_id};
        await close();
      }
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-${origin}-${damage}-approved-input`, options, installed);
      const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const sourceReads = () => org.seen.filter(({path}) =>
        path?.startsWith('/services/data/v62.0/query?')).length;
      assert.equal(sourceReads(), withSource ? 1 : 0);
      const executionAttempts = await heldEffectComputeAttempts(fixture, transport, withSource ? 'source' : 'values');
      const signed = await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);
      const traffic = org.seen.length;
      await damageRetainedEffectResult(hostInput.directory, run.ref.runDefinitionCid, damage);

      const resumed = await open(transport);
      const found = await resumed.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const original = await resumed.client.attach(run.ref);
      const failed = await original.reconcile();
      const code = 'ACTQL_E_RESUME_REVALIDATION_FAILED';
      assert.equal(failed.status, 'failed');
      assert.equal(failed.run_id, held.run_id);
      assert.equal(failed.terminal_error?.code, code);
      assert.equal(failed.result_available, false);
      assert.deepEqual((await resumed.client.resolveCheckpoints(signed)).results.map(item => item.status), ['duplicate']);
      if (healthy !== undefined) {
        const unrelated = await resumed.client.attach(healthy.ref);
        assert.deepEqual(unrelated.ref, healthy.ref);
        const stillPublished = await unrelated.status();
        assert.equal(stillPublished.run_id, healthy.runId);
        assert.equal(stillPublished.status, 'succeeded');
        assert.deepEqual(await unrelated.result('answer').all(), healthyRows);
      }
      await resumed.close();
      const coldTransport = transport === 'local' ? 'https' : 'local';
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: coldTransport, status: 'failed', result, code,
        executionAttempts,
        ...(healthy === undefined ? {} : {unrelated: {...healthy, rows: healthyRows}})});
      assert.deepEqual(writes(), []);
      if (withSource) assert.deepEqual(org.records(), storedRecords);
      assert.equal(sourceReads(), withSource ? 1 : 0);
      assert.equal(org.seen.length, traffic);
    });
  }

  for (const transport of ['local', 'https'] as const) {
    test(`an adopted Salesforce claim renews between target reads (${transport})`, async t => {
      const ids = ['a00000000000001', 'a00000000000002', 'a00000000000003'];
      const checkedTargets: string[] = [];
      let resumed = false;
      const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-renew-claim-between-reads', {
        initialTransport: transport, valuesIds: ids,
        sourceProvider: {onTargetRead(id) {
          if (resumed) {
            checkedTargets.push(id);
            t.mock.timers.tick(11_000);
          }
        }},
      });
      const {held, hostInput, open, org, run, writes} = fixture;
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      const host = await open(transport);
      const original = await host.client.attach(run.ref);
      const started = Date.now();
      t.mock.timers.enable({apis: ['Date'], now: started});
      const rows = ids.map(id => ({id}));
      try {
        resumed = true;
        const state = await original.reconcile({signal: AbortSignal.timeout(30_000)});
        resumed = false;
        assert.equal(Date.now() - started, 33_000);
        assert.deepEqual(checkedTargets, ids);
        assert.equal(state.run_id, held.run_id);
        assert.equal(state.status, 'succeeded');
        assert.deepEqual(await original.result('answer').all(), rows);
        assert.deepEqual(writes().map(({path}) => path!.split('/').at(-1)), ids);
      } finally {
        resumed = false;
        try {
          await host.close();
        } finally {
          t.mock.timers.reset();
        }
      }
      const traffic = org.seen.length;
      const coldTransport = transport === 'local' ? 'https' : 'local';
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: coldTransport, status: 'succeeded', rows, result: 'answer'});
      assert.equal(org.seen.length, traffic);
    });

    test(`a recovered Salesforce claim that expires during its target read sends no further PATCH (${transport})`, async t => {
      const firstId = 'a00000000000001';
      const secondId = 'a00000000000002';
      let expireClaim = false;
      const reads: string[] = [];
      const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-recovery-claim-expires-at-target-read', {
        initialTransport: transport,
        sourceProvider: {onTargetRead(id) {
          if (expireClaim) {
            reads.push(id);
            // Move the existing claim clock while the mock is answering the target read.
            t.mock.timers.tick(30_001);
            expireClaim = false;
          }
        }},
      });
      const {directory, held, hostInput, open, org, run, writes} = fixture;
      await stopAfterApproval(fixture);
      const mark = join(dirname(directory), 'expire-during-target-read.lease-expiry');
      await stopAtUpdateReceipt(transport, {host: hostInput, ref: run.ref, at: 'typed-receipt', mark});
      const patches = () => writes().map(({path}) => path!.split('/').at(-1));
      const original = patches();
      assert.deepEqual(original, [firstId]);
      const expiry = Number(await readFile(mark, 'utf8'));
      assert.ok(Number.isSafeInteger(expiry));
      t.mock.timers.enable({apis: ['Date'], now: expiry + 1});

      const host = await open(transport);
      const recovered = await host.client.attach(run.ref);
      assert.deepEqual(recovered.ref, run.ref);
      expireClaim = true;
      const attempt = await recovered.reconcile({signal: AbortSignal.timeout(12_000)}).then(value => ({value}),
        error => ({error: {code: error.code, status: error.status}}));
      const state = await recovered.status();
      t.diagnostic(JSON.stringify({attempt, reads, runStatus: state.status, resultAvailable: state.result_available,
        patches: patches()}));
      assert.deepEqual(reads, [secondId]);
      assert.deepEqual(patches(), original);
      assert.deepEqual(org.records()!.map(({Name}) => Name), [firstId, 'record-2', 'record-3']);
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'resuming');
      assert.equal(state.result_available, false);
      assert.deepEqual(attempt, {error: {code: 'ResumeClaimStale', status: 409}});
      await host.close();
      assert.deepEqual(patches(), original);
    });
  }

  test('HTTPS Salesforce recovery refuses an expired claim before the next provider request', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-claim-expires-after-commit', {initialTransport: 'https'});
    const {directory, held, hostInput, ids, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'expire-after-claim-commit.lease-expiry');
    await stopAtUpdateReceipt('https', {host: hostInput, ref: run.ref, at: 'typed-receipt', mark});
    const paths = () => writes().map(({path}) => path!.split('/').at(-1));
    assert.deepEqual(paths(), [ids[0]]);
    const expiry = Number(await readFile(mark, 'utf8'));
    assert.ok(Number.isSafeInteger(expiry));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});

    const host = await open('https');
    const recovered = await host.client.attach(run.ref);
    assert.deepEqual(recovered.ref, run.ref);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journal = join(directory, stateDirectory, journalDatabaseFile);
    const execute = DatabaseSync.prototype.exec;
    let expiredClaim = false;
    // Move the clock after the new claim is durable and before the Work can start provider I/O.
    const commit = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = execute.call(this, sql);
      if (!expiredClaim && sql === 'COMMIT' && this.location('main') === journal) {
        const claimedUntil = claimedUpdateLeaseExpiry(this, run.ref.runDefinitionCid);
        if (claimedUntil !== undefined && claimedUntil > expiry) {
          assert.ok(claimedUntil > Date.now());
          expiredClaim = true;
          t.mock.timers.setTime(claimedUntil + 1);
        }
      }
      return result;
    });
    const traffic = org.seen.length;
    try {
      await assert.rejects(recovered.reconcile({signal: AbortSignal.timeout(12_000)}),
        {code: 'ResumeClaimStale', status: 409});
    } finally {
      commit.mock.restore();
    }
    assert.equal(expiredClaim, true);
    const state = await recovered.status();
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.status, 'resuming');
    assert.equal(state.result_available, false);
    assert.equal(org.seen.length, traffic);
    assert.deepEqual(paths(), [ids[0]]);
    await host.close();

    const reopened = await open('local');
    try {
      const original = await reopened.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const settled = await original.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(settled.run_id, held.run_id);
      assert.equal(settled.status, 'succeeded');
      assert.deepEqual(await original.result('answer').all(), ids.map(id => ({id})));
      assert.deepEqual(paths(), ids);
      assert.ok(org.seen.slice(traffic).every(({path}) => !path?.endsWith('/' + ids[0])));
    } finally {
      await reopened.close();
    }
  });

  for (const {firstRejected, transport} of [
    {firstRejected: false, transport: 'local'}, {firstRejected: false, transport: 'https'},
    {firstRejected: true, transport: 'https'},
  ] as const) test(
      `a cold Salesforce UPDATE retains its first ${firstRejected ? 'rejected' : 'applied'} receipt when the next target changes (${transport})`, async t => {
    const ids = ['a00000000000001', 'a00000000000002', 'a00000000000003'];
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-resume-stale-unsent-target', firstRejected
      ? {withSource: true, sourceProgram: {onItemFailure: 'continue'},
          sourceProvider: {rejectWrites: [1]}}
      : {valuesIds: ids, initialTransport: transport});
    const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
    const captured = await capturedPayloadFiles(directory);
    assert.ok(captured.length > 0);
    const result = firstRejected ? 'updates' : 'answer';
    const signed = await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'stale-target-receipt.lease-expiry');
    await stopAtUpdateReceipt(transport, {host: hostInput, ref: run.ref, at: 'typed-receipt', mark,
      response: firstRejected ? 400 : 204});
    const paths = ids.map(id => `/services/data/v62.0/sobjects/${resource}/${id}`);
    // Source filters out record-2. Its next unsent target is record-3.
    const next = firstRejected ? 2 : 1;
    const firstPatch = ['PATCH', paths[0], firstRejected ? expectedBodies.a00000000000001 : JSON.stringify({Name: ids[0]})];
    const patches = () => writes().map(({method, path, body}) => [method, path, body]);
    assert.deepEqual(patches(), [firstPatch]);
    org.setRecord(ids[next]!, {Name: 'changed-while-stopped'});
    const expectedRecords = firstRejected ? ['record-1', 'record-2', 'changed-while-stopped']
      : [ids[0], 'changed-while-stopped', 'record-3'];
    assert.deepEqual(org.records()!.map(({Name}) => Name), expectedRecords);

    const expiry = Number(await readFile(mark, 'utf8'));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
    const traffic = org.seen.length;
    const resumed = await open(transport);
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const failed = await original.reconcile();
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.run_id, held.run_id);
    assert.equal(failed.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
    assert.equal(failed.result_available, false);
    assert.deepEqual(patches(), [firstPatch]);
    const observed = org.seen.slice(traffic);
    assert.equal(observed.filter(({method, path}) => method === 'GET' && path === paths[next]).length, 1);
    assert.ok(observed.every(({path}) => path !== paths[0]));
    await resumed.close();

    const afterRefusal = org.seen.length;
    const cold = await open(transport);
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    assert.deepEqual(await restored.status(), failed);
    assert.deepEqual(await restored.reconcile(), failed);
    await assert.rejects(restored.result(result).all());
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    assert.equal(org.seen.length, afterRefusal);
    assert.deepEqual(patches(), [firstPatch]);
    assert.deepEqual(org.records()!.map(({Name}) => Name), expectedRecords);
    await cold.close();
    assert.deepEqual((await capturedPayloadFiles(directory)).filter(name => captured.includes(name)), captured);
    await assertNoLegacyModelDatabases(directory);
  });
}

export function registerSalesforceAuthorizationTests() {
  test('adopted Salesforce HTTPS rejects caller-selected approval claims before opening the Journal', async t => {
    const {directory, org} = await installAdoptedSalesforceUpdate(t, {});
    const providerRequests = org.seen.length;
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const observerUrl = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
    const {observeCombinedRunJournal, registerSqliteOpenRecorder} = await import(observerUrl.href);
    const observeJournal = observeCombinedRunJournal(directory, {requireCombined: false});
    const recorder = registerSqliteOpenRecorder();
    try {
      const options = {directory,
        authenticate: () => assert.fail('Invalid options reached authentication'),
        authorization: {principal, connection: 'cli', realization: 'source-free-values',
          currentAccount: () => assert.fail('Invalid options opened the Account'),
          effectRequiredClaims: ['unknown_claim']}};
      await assert.rejects(openInstalledRemoteHttpHost(options),
        {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
      assert.deepEqual(observeJournal(), {combined: 0, legacy: 0});
      assert.equal(org.seen.length, providerRequests);
    } finally {
      recorder.deregister();
    }
  });

  test('Account allow applies the selected Salesforce UPDATE without a Checkpoint', async t => {
    const {hostInput, mapping, open, org} = await installAdoptedSalesforceUpdate(t,
      {commitOutcome: 'allow', secondUpdateMapping: true});
    const host = await open('local');
    const ids = ['a00000000000001', 'a00000000000002'];
    const rows = ids.map(id => ({id}));
    const run = await host.client.run(salesforceValuesUpdateDocument(mapping.mappingRef, ids), {
      format: 'json', submissionRef: host.client.newSubmission({nonce: 'salesforce-direct-update'}),
    });
    const state = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.checkpoint, undefined);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual((await host.client.checkpoints()).items, []);
    assert.deepEqual(await run.result('answer').all(), rows);
    await host.close();
    for (const id of ids) {
      const target = `/services/data/v62.0/sobjects/${resource}/${id}`;
      assert.deepEqual(org.seen.filter(({path}) => path === target).map(({method}) => method),
        ['GET', 'GET', 'PATCH'], 'Preview and current target precede the single allowed write');
    }
    const mutations = org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST');
    assert.deepEqual(mutations.map(({method, path, body}) => [method, path, body]), ids.map(id =>
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})]));
    const requests = org.seen.length;
    const pid = await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: state.run_id,
      transport: 'local', status: 'succeeded', result: 'answer', rows, physicalStop: 'confirmed'});
    assert.notEqual(pid, process.pid);
    assert.equal(org.seen.length, requests);
  });

  for (const secondUpdateMapping of [false, true]) test(
    'Salesforce Effect commit denial is enforced without a decision callback' +
      (secondUpdateMapping ? ' with two installed Mappings' : ''), async t => {
    const {mapping, open, org} = await installAdoptedSalesforceUpdate(t, {commitOutcome: 'deny', secondUpdateMapping});
    const host = await open('https');
    const submissionRef = host.client.newSubmission({nonce: 'salesforce-denied-commit-without-callback'});
    const document = salesforceValuesUpdateDocument(mapping.mappingRef,
      ['a00000000000001', 'a00000000000002']);
    const run = await host.client.run(document, {format: 'json', submissionRef});
    const state = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(state.status, 'failed');
    assert.equal(state.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
    assert.equal(state.result_available, false);
    assert.deepEqual((await host.client.checkpoints()).items, []);
    await host.close();

    const cold = await open('local');
    const original = await cold.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.deepEqual(await original.status(), state);
    await assert.rejects(original.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    await cold.close();
    assert.equal(org.seen.filter(({method}) => method === 'PATCH' || method === 'POST').length, 0);
  });

  for (const selected of [resource, 'Other_Record__c']) test(
    `adopted Salesforce writes only the selected Mapping from a shared Site (${selected})`, async t => {
    const id = 'a00000000000001';
    const options = {secondUpdateMapping: true, selectedUpdateResource: selected, valuesIds: [id]};
    const installed = await installAdoptedSalesforceUpdate(t, options);
    const before = installed.org.seen.length;
    const {mapping} = installed;
    const target = `connector://crm-main/${selected}`;
    const document = salesforceValuesUpdateDocument(mapping.mappingRef, [id], selected);
    const planning = await installed.open('https');
    try {
      const plan = (await planning.client.explain(JSON.parse(document), {kind: 'program'})).plan;
      assert.ok('effect_set' in plan);
      assert.deepEqual(plan.effect_set.members.map(({effect_id, effect_kind, contract}) =>
        ({effect_id, effect_kind, contract})), [{effect_id: 'save_0', effect_kind: 'update',
        contract: {kind: 'mapping', reference: mapping.mappingRef, contract_cid: mapping.mappingCid,
          declared_target: target}}]);
      assert.equal(installed.org.seen.length, before);
    } finally {
      await planning.close();
    }
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-select-one-installed-mapping',
      {...options, valuesProgram: () => document}, installed);
    const {held, open, org, run, writes} = fixture;
    const selectedPath = `/services/data/v62.0/sobjects/${selected}/${id}`;
    const targetReads = () => org.seen.filter(({method, path}) => method === 'GET' && path === selectedPath);
    assert.equal(targetReads().length, 1);
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);
    const resumed = await open('https');
    const original = await resumed.client.attach(run.ref);
    const settled = await original.reconcile({signal: AbortSignal.timeout(12_000)});
    assert.equal(settled.run_id, held.run_id);
    assert.equal(settled.status, 'succeeded', JSON.stringify(settled));
    assert.deepEqual(await original.result('answer').all(), [{id}]);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', selectedPath, JSON.stringify({Name: id})],
    ]);
    assert.equal(targetReads().length, 2);
    const other = selected === resource ? 'Other_Record__c' : resource;
    assert.equal(org.seen.slice(before).some(({path}) => path?.includes(`/${other}/`)), false);
    await resumed.close();
    const traffic = org.seen.length;
    await verifyColdUpdate({host: installed.hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'succeeded', rows: [{id}], result: 'answer', physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  for (const permission of ['read', 'commit'] as const) {
    test(`revoking Salesforce ${permission} before first dispatch stops the same approved Run`, async t => {
      const installed = await installAdoptedSalesforceUpdate(t, {});
      const before = await capturedPayloadFiles(installed.directory);
      const fixture = await holdAdoptedSalesforceUpdate(
        t, `salesforce-revoked-${permission}-before-dispatch`, {observeRetirement: true}, installed);
      assert.notDeepEqual(await capturedPayloadFiles(fixture.directory), before);
      const signed = await stopAfterApproval(fixture);
      await assertRevokedSalesforceApproval(fixture, signed, before,
        permission === 'commit' ? 'salesforce-update' : 'salesforce-target-read', 0);
    });

    test(`revoking Salesforce ${permission} after a partial apply refuses the same Run without another write`, async t => {
      const firstId = 'a00000000000001';
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-partial-apply-revoked-${permission}`);
      const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const signed = await stopAfterApproval(fixture);
      const mark = join(dirname(directory), 'partial-apply-account.lease-expiry');
      await stopAtUpdateReceipt('https', {host: hostInput, ref: run.ref, at: 'typed-receipt', mark});
      const retained = async () => ({
        receipts: readCommittedEffectReceipts(directory, run.ref.runDefinitionCid),
        files: await capturedPayloadFiles(directory),
      });
      const partial = await retained();
      assert.equal(partial.receipts.length, 1);
      assert.equal(JSON.parse(Buffer.from(partial.receipts[0]!.body as Uint8Array).toString('utf8')).typed_outcome.state,
        'applied');
      assert.ok(partial.files.some(file => file.startsWith('payload-')));
      assert.ok(partial.files.some(file => file.startsWith('alloc-')));
      const patches = () => writes().map(({method, path, body}) => [method, path, body]);
      const expected = [['PATCH', `/services/data/v62.0/sobjects/${resource}/${firstId}`,
        JSON.stringify({Name: firstId})]];
      assert.deepEqual(patches(), expected);
      assert.deepEqual(org.records()!.map(({Name}) => Name), [firstId, 'record-2', 'record-3']);

      const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
      const entryId = permission === 'commit' ? 'salesforce-update' : 'salesforce-target-read';
      const revoked = account.entries.find((entry: {entry_id: string}) => entry.entry_id === entryId);
      assert.equal(revoked?.outcome, permission === 'commit' ? 'delegate' : 'allow');
      revoked.outcome = 'deny';
      const accountPath = join(directory, 'current-account.json');
      await writeFile(accountPath, canonicalJson(account), {mode: 0o600});
      const current = {...hostInput, accountPath};
      const expiry = Number(await readFile(mark, 'utf8'));
      t.mock.timers.enable({apis: ['Date'], now: expiry + 1});

      const traffic = org.seen.length;
      const resumed = await open('https', current);
      const original = await resumed.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const reconciled = await original.reconcile({signal: AbortSignal.timeout(12_000)});
      const state = await original.status();
      assert.equal(org.seen.length, traffic);
      assert.deepEqual(patches(), expected);
      assert.deepEqual(org.records()!.map(({Name}) => Name), [firstId, 'record-2', 'record-3']);
      assert.deepEqual(reconciled, state);
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'failed');
      assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      await assert.rejects(original.result('answer').all());
      await resumed.close();
      assert.deepEqual(await retained(), partial);

      const afterRefusal = org.seen.length;
      const cold = await open('https', current);
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(await restored.status(), state);
      assert.deepEqual(await restored.reconcile(), state);
      await assert.rejects(restored.result('answer').all());
      assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
      await cold.close();
      assert.deepEqual(await retained(), partial);
      assert.equal(org.seen.length, afterRefusal);
    });
  }

  for (const boundary of ['capture', 'preview'] as const) {
    test(`a Salesforce Source-backed UPDATE ${boundary} failure leaves no answerable checkpoint`, async t => {
      const fixture = await installSourceGrantFixture(t, {
        sourceProvider: boundary === 'capture' ? {queryFailureStatus: 503}
          : {onQuery: () => fixture.org.setNameUpdateable(false)}});
      const {mapping, open, org} = fixture;
      const first = await open();
      const seen = org.seen.length;
      const submissionRef = first.client.newSubmission({nonce: `salesforce-rce-${boundary}-failure`});
      const run = await first.client.run(readComputeEffectProgram(mapping.mappingRef),
        {format: 'json', submissionRef});
      const deadline = AbortSignal.timeout(12_000);
      let state = await run.status();
      while (state.status !== 'waiting_checkpoint' && !terminalStates.includes(state.status)) {
        await sleep(50, undefined, {signal: deadline});
        state = await run.status();
      }
      assert.equal(state.status, 'failed', JSON.stringify(state));
      assert.equal(state.terminal_error?.code, boundary === 'capture'
        ? 'ACTQL_E_SOURCE_HTTP_REJECTED' : 'ACTQL_E_EFFECT_TARGET_REFUSED');
      assert.equal(state.result_available, false);
      assert.deepEqual((await first.client.checkpoints()).items, []);
      await assert.rejects(run.result('updates').all());
      const requests = org.seen.slice(seen);
      assert.equal(requests.filter(item => item.method === 'GET' &&
        item.path?.startsWith('/services/data/v62.0/query')).length, 1);
      assert.equal(requests.filter(item => item.method === 'PATCH' || item.method === 'POST').length, 0);
      await first.close();
      assert.equal(state.control?.physical_stop, 'confirmed');
      fixture.assertReturnedSourceGrantsRetired();

      const reopened = await open();
      const found = await reopened.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await reopened.client.attach(run.ref);
      assert.deepEqual(await restored.status(), state);
      assert.deepEqual((await reopened.client.checkpoints()).items, []);
      await assert.rejects(restored.result('updates').all());
      assert.deepEqual(org.seen.slice(seen), requests);
      await reopened.close();
      fixture.assertReturnedSourceGrantsRetired();
    });
  }

  for (const at of ['before-capture-commit', 'after-capture-commit'] as const) {
    test(`cold Salesforce reconciliation observes an unconfirmed stop after a crash at ${at}`, async t => {
      const {open, org, mapping, hostInput} = await installAdoptedSalesforceUpdate(t, {withSource: true});
      const providerRequestsBefore = org.seen.length;
      const document = readComputeEffectProgram(mapping.mappingRef);
      const submissionRef = await withStoppedUpdateHost({host: hostInput, at}, async client => {
        const ref = client.newSubmission({nonce: `salesforce-source-effect-${at}`});
        await assert.rejects(client.run(document, {format: 'json', submissionRef: ref}),
          {code: 'SubmissionUnknown'});
        return ref;
      });
      const interruptedFiles = await capturedPayloadFiles(hostInput.directory);
      assert.ok(interruptedFiles.length > 0);
      const trafficAfterCut = org.seen.length;

      const cold = await open('https');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      const run = await cold.client.attach(found.admission.ref);
      const status = await run.status();
      assert.equal(status.status, 'needs_reconciliation');
      assert.deepEqual(status.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
      assert.equal(status.control?.physical_stop, 'unknown');
      assert.equal(status.result_available, false);
      const executionAttempts = await effectComputeAttempts(run);
      const replay = await cold.client.run(document, {format: 'json', submissionRef});
      assert.deepEqual(replay.ref, run.ref);
      assert.deepEqual(await replay.status(), status);

      const observation = await run.reconcile();
      assert.equal(observation.run_id, status.run_id);
      assert.equal(observation.status, 'needs_reconciliation');
      assert.deepEqual(observation.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
      assert.equal(observation.control?.physical_stop, 'unknown');
      assert.equal(observation.result_available, false);
      assert.deepEqual(await run.reconcile(), observation);
      assert.deepEqual(await run.status(), status);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await assert.rejects(run.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual((await run.explain()).execution_attempts, executionAttempts);
      await cold.close();
      const coldPid = await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: status.run_id, transport: 'https',
        status: 'needs_reconciliation', result: 'updates', physicalStop: 'unknown', recordedState: status, observation,
        submissionRef, document, executionAttempts});
      assert.notEqual(coldPid, process.pid);
      assert.deepEqual(await capturedPayloadFiles(hostInput.directory), interruptedFiles);
      assert.equal(org.seen.length, trafficAfterCut);

      const requests = org.seen.slice(providerRequestsBefore);
      assert.equal(requests.filter(item => item.path?.startsWith('/services/data/v62.0/query?')).length, 1);
      assert.equal(requests.filter(item => item.method === 'PATCH').length, 0);
    });
  }

  for (const [name, sourceReadOutcome, transport] of [
    ['a denied Salesforce Source leaves the same failed Run without provider I/O', 'deny', 'https'],
    ['an unanswered Salesforce Source delegation fails before computation or provider I/O (local)', 'delegate', 'local'],
    ['an unanswered Salesforce Source delegation fails before computation or provider I/O (https)', 'delegate', 'https'],
  ] as const) {
    test(name, async t => {
      const {open, org, mapping} = await installAdoptedSalesforceUpdate(t, {withSource: true, sourceReadOutcome});
      const traffic = org.seen.length;
      const first = await open(transport);
      const submissionRef = first.client.newSubmission({nonce: `salesforce-source-read-${sourceReadOutcome}-${transport}`});
      const run = await first.client.run(readComputeEffectProgram(mapping.mappingRef), {format: 'json', submissionRef});
      const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed', JSON.stringify(failed));
      assert.equal(failed.result_available, false);
      if (sourceReadOutcome === 'delegate') {
        assert.equal(failed.terminal_error?.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
      }
      assert.deepEqual((await run.explain()).execution_attempts ?? [], []);
      assert.equal(org.seen.length, traffic);
      assert.deepEqual((await first.client.checkpoints()).items, []);
      await first.close();

      const cold = await open(transport === 'https' ? 'local' : 'https');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      assert.deepEqual(await saved.status(), failed);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await assert.rejects(saved.result('updates').all());
      assert.equal(org.seen.length, traffic);
      await cold.close();
    });
  }

  for (const [transport, changedBeforeApproval] of [
    ['local', false], ['https', false], ['https', true],
  ] as const) {
    const boundary = changedBeforeApproval ? 'the Source-backed Preview' : 'signed approval';
    test(`a Salesforce target changed after ${boundary} is refused before any write (${transport})`, async t => {
      const options = {withSource: true, initialTransport: transport};
      const installation = await installSourceGrantFixture(t, options);
      const before = await capturedPayloadFiles(installation.directory);
      const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-stale-preview', options, installation);
      const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const captured = await capturedPayloadFiles(directory);
      assert.notDeepEqual(captured, before);
      const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
      assert.equal(queries().length, 1);
      installation.assertReturnedSourceGrantsRetired();
      const target = 'a00000000000003';
      const name = changedBeforeApproval ? 'changed-after-preview' : 'changed-after-approval';
      const expectedRecords = storedRecords.map(record => record.Id === target ? {...record, Name: name} : record);
      assert.deepEqual(org.records(), storedRecords);
      if (changedBeforeApproval) org.setRecord(target, {Name: name});
      const signed = await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);
      assert.deepEqual(await capturedPayloadFiles(directory), captured);
      assert.deepEqual(org.records(), changedBeforeApproval ? expectedRecords : storedRecords);
      if (!changedBeforeApproval) org.setRecord(target, {Name: name});

      const beforeRefresh = org.seen.length;
      const resumed = await open(transport);
      const attached = await resumed.client.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      const signal = AbortSignal.timeout(12_000);
      const failed = await attached.reconcile({signal});
      assert.deepEqual(await attached.wait({signal}), failed);
      assert.equal(failed.status, 'failed', JSON.stringify(failed));
      assert.equal(failed.run_id, held.run_id);
      assert.equal(failed.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
      assert.equal(failed.control?.physical_stop, 'confirmed');
      assert.equal(failed.result_available, false);
      assert.deepEqual(writes(), []);
      assert.equal(queries().length, 1);
      assert.equal(org.seen.slice(beforeRefresh).filter(({method, path}) =>
        method === 'GET' && path === `/services/data/v62.0/sobjects/${resource}/${target}`).length, 1);
      assert.deepEqual(org.records(), expectedRecords);
      const traffic = org.seen.length;
      await resumed.close();
      assert.deepEqual(await capturedPayloadFiles(directory), before);

      const coldTransport = transport === 'local' ? 'https' : 'local';
      const cold = await open(coldTransport);
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(await saved.status(), failed);
      assert.deepEqual(await saved.reconcile(), failed);
      await assert.rejects(saved.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      const replay = await cold.client.resolveCheckpoints(signed);
      assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
      await cold.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: coldTransport,
        status: 'failed', result: 'updates', code: 'ACTQL_E_RESUME_REVALIDATION_FAILED', physicalStop: 'confirmed'});
      assert.deepEqual(await capturedPayloadFiles(directory), before);
      assert.equal(org.seen.length, traffic);
    });
  }

  test('an adopted Salesforce UPDATE uses the target observed after Source acquisition', async t => {
    const options: UpdateOptions = {withSource: true, sourceProvider: {onQuery: () => {
      orgFixture.org.setRecord('a00000000000001', {Name: 'changed-outside'});
    }}};
    const orgFixture = await installAdoptedSalesforceUpdate(t, options);
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-pre-preview', options, orgFixture);
    const {held, open, org, run, submissionRef, writes} = fixture;
    const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    assert.equal(queries().length, 1);
    assert.equal(org.records()![0]!.Name, 'changed-outside');
    assert.ok(orgFixture.credentialRequests() > 0);
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    await original.reconcile();
    const published = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(published.status, 'succeeded', JSON.stringify(published));
    assert.equal(published.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      expectedUpdates.map(({Id, next_name}) =>
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
    assert.deepEqual(org.records(), expectedOrgAfterSuccess);
    assert.deepEqual(await original.result('updates').all(), expectedUpdates);
    assert.equal(queries().length, 1);
    const traffic = org.seen.length;
    await resumed.close();

    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    const observed = await restored.status();
    assert.equal(observed.status, 'succeeded');
    assert.equal(observed.run_id, published.run_id);
    assert.equal(observed.revision, published.revision);
    assert.equal(observed.result_available, true);
    assert.deepEqual(await restored.result('updates').all(), expectedUpdates);
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    assert.equal(org.seen.length, traffic);
    await cold.close();
  });

  for (const revokedBy of ['account', 'catalog'] as const) {
    test(`an approved Salesforce Source-backed UPDATE stops when the ${revokedBy} denies the commit`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-rce-commit-${revokedBy}`, {withSource: true});
      const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
      assert.equal(queries().length, 1);
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);
      const providerRequestsBeforeResume = org.seen.length;

      let current = hostInput;
      if (revokedBy === 'account') {
        const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
        const commit = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'salesforce-update');
        assert.equal(commit?.outcome, 'delegate');
        commit.outcome = 'deny';
        const accountPath = join(directory, 'current-account.json');
        await writeFile(accountPath, canonicalJson(account), {mode: 0o600});
        current = {...hostInput, accountPath};
      } else {
        org.setNameUpdateable(false);
      }

      const resumed = await open('https', current);
      const same = await resumed.client.attach(run.ref);
      assert.deepEqual(same.ref, run.ref);
      await same.reconcile();
      const failed = await same.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed', JSON.stringify(failed));
      assert.equal(failed.run_id, held.run_id);
      assert.equal(failed.result_available, false);
      assert.deepEqual(writes(), []);
      assert.equal(queries().length, 1);
      await assert.rejects(same.result('updates').all());
      if (revokedBy === 'account') {
        assert.equal(failed.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
        assert.equal(org.seen.length, providerRequestsBeforeResume);
      }
      const traffic = org.seen.length;
      await resumed.close();

      const cold = await open('https', current);
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(await restored.status(), failed);
      await assert.rejects(restored.result('updates').all());
      assert.equal(org.seen.length, traffic);
      await cold.close();
    });
  }

  test('an adopted Salesforce Catalog outage preserves its approved Source-backed UPDATE', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-catalog-outage', {withSource: true});
    const {directory, held, open, org, run, submissionRef, writes} = fixture;
    const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    assert.equal(queries().length, 1);
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    // Keep the same claim lease across the outage and the cold retry.
    t.mock.timers.enable({apis: ['Date'], now: Date.now()});
    org.setDescribeStatus(503);
    const beforeOutage = org.seen.length;
    const resumed = await open();
    const attached = await resumed.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    await assert.rejects(attached.reconcile(), {code: 'RunStateObservationUnavailable'});
    const duringOutage = org.seen.slice(beforeOutage);
    assert.equal(duringOutage.filter(item => item.method === 'GET' &&
      item.path === `/services/data/v62.0/sobjects/${resource}/describe`).length, 1);
    const resuming = await attached.status();
    assert.equal(resuming.run_id, held.run_id);
    assert.equal(resuming.status, 'resuming');
    assert.equal(resuming.result_available, false);
    assert.deepEqual(writes(), []);
    assert.equal(queries().length, 1);
    await resumed.close();

    org.setDescribeStatus(200);
    const traffic = org.seen.length;
    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    const observation = await restored.status();
    assert.equal(observation.status, 'resuming');
    assert.equal(observation.run_id, resuming.run_id);
    assert.equal(observation.revision, resuming.revision);
    assert.equal(observation.result_available, false);
    assert.deepEqual(writes(), []);
    assert.equal(queries().length, 1);
    await assert.rejects(restored.reconcile(), {code: 'RunStateObservationUnavailable'});
    assert.deepEqual(await restored.status(), observation);
    assert.equal(org.seen.length, traffic);
    await cold.close();

    // Read the original lease only to position the test clock. The public
    // Run, Result, and provider transcript establish what actually happened.
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const leaseExpiry = claimedUpdateLeaseExpiry(database, run.ref.runDefinitionCid);
      assert.ok(leaseExpiry !== undefined && leaseExpiry > Date.now());
      t.mock.timers.setTime(leaseExpiry + 1);
    } finally {
      database.close();
    }
    const retry = await open();
    const same = await retry.client.attach(run.ref);
    assert.deepEqual(same.ref, run.ref);
    await same.reconcile();
    const completed = await same.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
    assert.equal(completed.run_id, held.run_id);
    assert.deepEqual(await same.result('updates').all(), expectedUpdates);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      expectedUpdates.map(({Id, next_name}) =>
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
    assert.equal(queries().length, 1);
    await retry.close();

    const completedTraffic = org.seen.length;
    const final = await open();
    const saved = await final.client.attach(run.ref);
    await saved.reconcile();
    assert.deepEqual(await saved.status(), completed);
    assert.deepEqual(await saved.result('updates').all(), expectedUpdates);
    assert.equal(org.seen.length, completedTraffic);
    await final.close();
  });

  for (const {transport, rejectedRow} of [
    {transport: 'local', rejectedRow: 1}, {transport: 'https', rejectedRow: 1},
    {transport: 'https', rejectedRow: 2},
  ] as const) test(`adopted Salesforce halts a Values UPDATE at rejected row ${rejectedRow} (${transport})`, async t => {
    const ids = rejectedRow === 1 ? ['a00000000000001', 'a00000000000003']
      : ['a00000000000001', 'a00000000000002', 'a00000000000003'];
    const fixture = await holdAdoptedSalesforceUpdate(t, `update-row-${rejectedRow}-refused`, {
      valuesIds: ids,
      initialTransport: transport,
      sourceProvider: {rejectWrites: [rejectedRow], storedRecords: storedRecords.map(record => ({...record}))},
    });
    const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open(transport);
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const reconciled = await original.reconcile();
    const failed = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.control?.physical_stop, 'confirmed');
    assert.equal(failed.run_id, held.run_id);
    assert.equal(failed.result_available, false);
    assert.deepEqual(reconciled, failed);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      ids.slice(0, rejectedRow).map(id =>
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})]));
    assert.deepEqual(org.records()!.map(record => record.Name),
      [rejectedRow === 1 ? 'record-1' : ids[0], 'record-2', 'record-3']);
    const traffic = org.seen.length;
    await resumed.close();

    const coldTransport = transport === 'local' ? 'https' : 'local';
    const cold = await open(coldTransport);
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(await saved.reconcile(), failed);
    assert.deepEqual(await saved.status(), failed);
    await assert.rejects(saved.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    await cold.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: coldTransport, status: 'failed', result: 'answer', code: failed.terminal_error?.code,
      physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  for (const readFaults of [0, 2]) {
    test(`an adopted Salesforce UPDATE recovers the saved rejected response without resending (${readFaults} read faults)`,
      async t => {
        const id = 'a00000000000001';
        const reply = [{message: 'é\r\nrejected', errorCode: 'INVALID_FIELD', fields: ['Name']}];
        const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-resume-saved-rejected-response-${readFaults}`, {
          valuesIds: [id],
          sourceProvider: {writeReplies: {1: {status: 400, body: reply}}},
        });
        const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
        const signed = await stopAfterApproval(fixture);
        const mark = join(dirname(directory), 'rejected-response.lease-expiry');
        await stopAtUpdateReceipt('https', {host: hostInput, ref: run.ref, at: 'raw-response', mark, response: 400});
        assert.deepEqual(writes().map(({method, path}) => [method, path]),
          [['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`]]);
        const traffic = org.seen.length;
        t.mock.timers.enable({apis: ['Date'], now: Number(await readFile(mark, 'utf8')) + 1});

        const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
        const journal = join(directory, stateDirectory, journalDatabaseFile);
        const responseReads: {key: string; failed: boolean}[] = [];
        let failNextResponseRead = false;
        // Intercept the fixed Journal's physical read of the saved response body.
        const prepare = DatabaseSync.prototype.prepare;
        t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
          const statement = prepare.call(this, sql);
          if (this.location('main') !== journal || !sql.startsWith('SELECT ') ||
              !sql.includes('actql_records WHERE namespace = ?1 AND record_key = ?2')) return statement;
          const iterate = statement.iterate;
          statement.iterate = (...args: unknown[]): ReturnType<typeof iterate> => {
            const [namespace, key] = args;
            if (namespace === 'client_effect_response_bytes' && /(?:SELECT body|THEN body END)/u.test(sql)) {
              assert.ok(typeof key === 'string');
              responseReads.push({key, failed: failNextResponseRead});
              if (failNextResponseRead) {
                failNextResponseRead = false;
                throw Object.assign(new Error('Injected saved response read failure'), {code: 'ERR_SQLITE_ERROR', errcode: 10});
              }
            }
            return Reflect.apply(iterate, statement, args);
          };
          return statement;
        });
        const resumed = await open('https');
        const original = await resumed.client.attach(run.ref);
        const pending = await original.status();
        assert.equal(pending.run_id, held.run_id);
        assert.equal(pending.result_available, false);
        for (let attempt = 1; attempt <= readFaults; attempt++) {
          failNextResponseRead = true;
          await assert.rejects(original.reconcile({signal: AbortSignal.timeout(12_000)}),
            {code: 'RunStateObservationUnavailable'});
          assert.equal(responseReads.filter(read => read.failed).length, attempt);
          const observed = await original.status();
          assert.deepEqual(observed, pending);
          assert.equal(org.seen.length, traffic);
        }

        const failed = await original.reconcile({signal: AbortSignal.timeout(12_000)});
        assert.equal(failed.run_id, held.run_id);
        assert.equal(failed.status, 'failed');
        assert.equal(failed.result_available, false);
        assert.ok(responseReads.some(read => !read.failed));
        assert.equal(new Set(responseReads.map(read => read.key)).size, 1);
        assert.equal(org.seen.length, traffic);
        await resumed.close();

        const cold = await open('local');
        const found = await cold.client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const restored = await cold.client.attach(run.ref);
        assert.deepEqual(await restored.reconcile(), failed);
        await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
        await cold.close();
        await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: 'local',
          status: 'failed', result: 'answer', code: failed.terminal_error?.code});
        assert.equal(org.seen.length, traffic);
      });
  }

  const providerError = (errorCode: string, fields?: string[]) => [{message: 'provider detail 42',
    errorCode, ...(fields === undefined ? {} : {fields})}];
  const writeReplyCases = [
    {label: '403 request limit', reply: {status: 403, body: providerError('REQUEST_LIMIT_EXCEEDED')}, expected: 'failed'},
    {label: '400 undeclared field', reply: {status: 400, body: providerError('INVALID_FIELD', ['Name', 'Secret__c'])},
      expected: 'failed'},
    {label: '404 record not found', reply: {status: 404, body: providerError('NOT_FOUND')}, expected: 'failed'},
    {label: '500 provider error', reply: {status: 500, body: providerError('UNKNOWN_EXCEPTION')},
      expected: 'needs_reconciliation'},
    {label: '503 unavailable', reply: {status: 503, body: providerError('SERVER_UNAVAILABLE')},
      expected: 'needs_reconciliation'},
    {label: '400 proxy page', reply: {status: 400, raw: '<html>Bad Request</html>'}, expected: 'needs_reconciliation'},
    {label: '400 uncertainty code', reply: {status: 400, body: providerError('SERVER_UNAVAILABLE')},
      expected: 'needs_reconciliation'},
  ] as const;
  for (const [ordinal, {label, reply, expected}] of writeReplyCases.entries()) {
    test(`adopted Salesforce retains its UPDATE outcome for ${label}`, async t => {
      const ids = ['a00000000000001', 'a00000000000002'];
      const fixture = await holdAdoptedSalesforceUpdate(t, `update-response-${ordinal}`, {
        valuesIds: ids, sourceProvider: {writeReplies: {1: reply}},
      });
      const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const answer = await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      const resumed = await open();
      const same = await resumed.client.attach(run.ref);
      assert.deepEqual(same.ref, run.ref);
      const state = await same.reconcile();
      assert.equal(state.status, expected);
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.result_available, false);
      assert.deepEqual(await same.status(), state);
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`, JSON.stringify({Name: ids[0]})],
      ]);
      const traffic = org.seen.length;
      await resumed.close();

      const cold = await open('local');
      const submitted = await cold.client.lookupSubmission(submissionRef);
      assert.equal(submitted.kind, 'ready');
      assert.deepEqual(submitted.admission.ref, run.ref);
      const saved = await cold.client.attach(submitted.admission.ref);
      assert.deepEqual(await saved.status(), state);
      assert.deepEqual(await saved.reconcile(), state);
      await assert.rejects(saved.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual((await cold.client.resolveCheckpoints(answer)).results.map(result => result.status), ['duplicate']);
      await cold.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: 'local',
        ...(expected === 'failed' ? {status: expected, code: state.terminal_error?.code} : {status: expected}), result: 'answer'});
      assert.equal(org.seen.length, traffic);
    });
  }
}

export function registerSalesforceProviderTests() {
  for (const {name, nonce, requestMemory} of [
    {name: 'adopted Salesforce UPDATE publishes all 43 rows beyond the inline ledger limit', nonce: 'update-past-inline-ledger',
      requestMemory: {retainedBytes: 2 * 1024 ** 3, executionBytes: 2 * 1024 ** 3}},
    {name: 'adopted Salesforce UPDATE publishes all 43 rows with the default request memory', nonce: 'update-default-memory'},
  ]) {
    test(name, async t => {
      const ids = Array.from({length: 43}, (_, index) => 'a' + String(index + 1).padStart(14, '0'));
      const fixture = await holdAdoptedSalesforceUpdate(t, nonce, {
        valuesIds: ids, requestMemory,
        sourceProvider: {storedRecords: ids.map((Id, ordinal) =>
          ({Id, Name: `record-${ordinal + 1}`, External_Key__c: `key-${ordinal + 1}`}))},
      });
      const {configurationDirectory, held, hostInput, open, org, run, writes} = fixture;
      const {native: {run: {request_memory: installedMemory}}} =
        JSON.parse(await readFile(join(configurationDirectory, 'run-installation.json'), 'utf8'));
      assert.deepEqual(installedMemory, requestMemory === undefined ? undefined :
        {retained_bytes: requestMemory.retainedBytes, execution_bytes: requestMemory.executionBytes});
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);
      const resumed = await open();
      const original = await resumed.client.attach(run.ref);
      const deadline = AbortSignal.timeout(120_000);
      const state = await original.reconcile({signal: deadline});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      const expectedRows = ids.map(id => ({id}));
      assert.deepEqual(await original.result('answer').all(), expectedRows);
      const requests = writes().map(({method, path, body}) => ({method, target: path?.split('/').at(-1), body}));
      assert.deepEqual(requests, ids.map(id => ({method: 'PATCH', target: id, body: JSON.stringify({Name: id})})));
      assert.deepEqual(org.records()?.map(record => record.Name), ids);
      const traffic = org.seen.length;
      await resumed.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: 'local', status: 'succeeded', rows: expectedRows, result: 'answer'});
      assert.equal(org.seen.length, traffic);
    });
  }

  test('a Salesforce UPDATE with a server error retains uncertainty after its transport closes', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-server-error', {
      valuesIds: ['a00000000000001'],
      sourceProvider: {writeReplies: {1: {status: 500, body: [
        {errorCode: 'SERVER_UNAVAILABLE', message: 'unavailable'},
      ]}}},
    });
    const {held, hostInput, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);
    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    const state = await original.reconcile();
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await original.status(), state);
    assert.equal(writes().length, 1);
    const traffic = org.seen.length;
    await resumed.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'needs_reconciliation', result: 'answer', physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  for (const lostReply of [false, true]) {
    const label = lostReply ? 'keeps a lost POST reply unresolved' : 'publishes the approved rows';
    test(`adopted Salesforce CREATE ${label} after cold approval recovery`, async t => {
      const ids = ['a00000000000001', 'a00000000000002'];
      const values = ids.map(id => ({id}));
      const createPath = `/services/data/v62.0/sobjects/${resource}/`;
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-create-${lostReply}`, {
        create: true, valuesIds: ids, loseWriteReplyOnce: lostReply,
        valuesProgram: mapping => JSON.stringify(effectProgram({save: {create: {
          target: `connector://crm-main/${resource}`, mapping, from: {result: 'rows'},
        }}}, values)),
        initialTransport: 'local',
      });
      const {held, hostInput, run, org, open, writes} = fixture;
      const signed = await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      const renewed = await open('local');
      const restored = await renewed.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      const state = await restored.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, lostReply ? 'needs_reconciliation' : 'succeeded', JSON.stringify(state));
      if (lostReply) {
        assert.equal(state.result_available, false);
        await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      } else {
        assert.deepEqual(await restored.result('answer').all(), values);
      }
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
        (lostReply ? ids.slice(0, 1) : ids).map(id =>
          ['POST', createPath, JSON.stringify({External_Key__c: id, Name: id})]));
      assert.equal(org.seen.filter(({method, path}) => method === 'GET' &&
        path?.startsWith(createPath) && path !== createPath + 'describe').length, 0);
      const observed = await restored.status();
      assert.equal(observed.result_available, !lostReply);
      await renewed.close();

      const traffic = org.seen.length;
      const cold = await open('https');
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      const coldState = await saved.status();
      assert.equal(coldState.run_id, observed.run_id);
      assert.equal(coldState.status, observed.status);
      assert.equal(coldState.revision, observed.revision);
      assert.deepEqual(coldState.control, observed.control);
      assert.equal(coldState.result_available, observed.result_available);
      if (!lostReply) assert.deepEqual(await saved.result('answer').all(), values);
      assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status),
        ['duplicate']);
      await cold.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: 'https', result: 'answer', ...(lostReply
          ? {status: 'needs_reconciliation' as const}
          : {status: 'succeeded' as const, rows: values})});
      assert.equal(org.seen.length, traffic);
    });
  }

  for (const kind of ['create', 'upsert'] as const) {
    test(`adopted Salesforce ${kind.toUpperCase()} recovers its saved raw response and sends only the remaining row`, async t => {
      const creating = kind === 'create';
      const interruptedBy = creating ? 'https' : 'local';
      const reopenedBy = creating ? 'local' : 'https';
      const raw = creating
        ? '{ "success": true, "id": "a00000000000009", "errors": [] }'
        : '{ "created": false, "success": true, "id": "a00000000000001", "errors": [] }';
      const status = creating ? 201 : 200;
      const fixture = await holdTwoSalesforceWrites(t, kind, `salesforce-${kind}-raw-response`, interruptedBy, {status, raw});
      const {directory, held, hostInput, ids, open, org, run, writes} = fixture;
      const values = ids.map(id => ({id}));
      const path = `/services/data/v62.0/sobjects/${resource}/`;
      const targetPath = path + 'External_Key__c/';
      const expected = creating
        ? ids.map(id => ['POST', path, JSON.stringify({External_Key__c: id, Name: id})])
        : ['..', 'a%2Fb'].map((key, index) =>
          ['PATCH', targetPath + key, JSON.stringify({Name: ids[index]})]);
      const executionAttempts = await heldEffectComputeAttempts(fixture, interruptedBy, 'values');
      const signed = await stopAfterApproval(fixture);
      const mark = join(dirname(directory), 'raw-response.lease-expiry');
      await stopAtUpdateReceipt(interruptedBy, {host: hostInput, ref: run.ref, at: 'raw-response', mark,
        response: {status, body: raw}});
      const writesOfRun = () => writes().map(({method, path, body}) => [method, path, body]);
      assert.deepEqual(writesOfRun(), expected.slice(0, 1));
      const trafficAfterCut = org.seen.length;
      const waiting = await open(reopenedBy);
      const attached = await waiting.client.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      const beforeExpiry = await attached.status();
      assert.equal(beforeExpiry.run_id, held.run_id);
      assert.equal(beforeExpiry.status, 'resuming');
      assert.equal(beforeExpiry.result_available, false);
      await waiting.close();
      assert.equal(org.seen.length, trafficAfterCut);

      const expiry = Number(await readFile(mark, 'utf8'));
      assert.ok(Number.isSafeInteger(expiry));
      const resumedAt = expiry + 1;
      t.mock.timers.enable({apis: ['Date'], now: resumedAt});
      const reopened = await open(reopenedBy);
      const recovered = await reopened.client.attach(run.ref);
      assert.deepEqual(recovered.ref, run.ref);
      const completed = await recovered.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(completed.run_id, held.run_id);
      assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
      assert.deepEqual(await recovered.result('answer').all(), values);
      assert.deepEqual(writesOfRun(), expected);
      const rechecked = org.seen.slice(trafficAfterCut)
        .filter(({method, path}) => method === 'GET' && path?.startsWith(targetPath))
        .map(({path}) => path);
      assert.deepEqual(rechecked, creating ? [] : [targetPath + 'a%2Fb']);
      if (!creating) assert.deepEqual(org.records()?.map(({External_Key__c, Name}) =>
        [External_Key__c, Name]), ids.map(id => [id, id]));
      assert.deepEqual((await reopened.client.resolveCheckpoints(signed)).results.map(result => result.status),
        ['duplicate']);
      await reopened.close();

      const settledTraffic = org.seen.length;
      const coldPid = await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: interruptedBy, status: 'succeeded', rows: values, result: 'answer', executionAttempts, resumedAt});
      assert.notEqual(coldPid, process.pid);
      assert.equal(org.seen.length, settledTraffic);
    });
  }

  for (const kind of ['create', 'upsert', 'update'] as const) {
    const prefixReceipt = kind === 'update';
    const interruptedBy = prefixReceipt ? 'local' : 'https';
    const description = prefixReceipt ? ' (after a saved first receipt)' : '';
    test(`adopted Salesforce ${kind.toUpperCase()} stays unknown after Dispatching COMMIT${description}`, async t => {
      const nonce = `salesforce-${kind}-dispatching-crash`;
      const fixture = kind === 'update'
        ? await holdAdoptedSalesforceUpdate(t, nonce, {
          initialTransport: interruptedBy, valuesIds: storedRecords.map(record => record.Id),
        })
        : await holdTwoSalesforceWrites(t, kind, nonce, interruptedBy);
      const {directory, document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const records = org.records()?.map(record => ({...record}));
      const executionAttempts = await heldEffectComputeAttempts(fixture, interruptedBy, 'values');
      const signed = await stopAfterApproval(fixture);
      const mark = join(dirname(directory), 'dispatching.lease-expiry');
      await stopAtUpdateReceipt(interruptedBy, {host: hostInput, ref: run.ref, at: 'dispatching', mark,
        ...(prefixReceipt ? {dispatchOrdinal: 2} : {})});
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), prefixReceipt
        ? [['PATCH', `/services/data/v62.0/sobjects/${resource}/${fixture.ids[0]}`, JSON.stringify({Name: fixture.ids[0]})]]
        : []);
      const expectedRecords = prefixReceipt
        ? records?.map(record => record.Id === fixture.ids[0] ? {...record, Name: fixture.ids[0]} : record)
        : records;
      assert.deepEqual(org.records(), expectedRecords);

      const trafficAfterCut = org.seen.length;
      t.mock.timers.enable({apis: ['Date'], now: Number(await readFile(mark, 'utf8')) + 1});
      const reopened = await open(interruptedBy);
      const found = await reopened.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const recovered = await reopened.client.attach(run.ref);
      assert.deepEqual(recovered.ref, run.ref);
      const uncertain = await recovered.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(uncertain.run_id, held.run_id);
      assert.equal(uncertain.status, 'needs_reconciliation', JSON.stringify(uncertain));
      assert.equal(uncertain.result_available, false);
      assert.deepEqual(await recovered.reconcile(), uncertain);
      await assert.rejects(recovered.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual((await reopened.client.run(document, {format: 'json', submissionRef})).ref, run.ref);
      assert.deepEqual((await reopened.client.resolveCheckpoints(signed)).results.map(result => result.status),
        ['duplicate']);
      await reopened.close();

      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: interruptedBy === 'https' ? 'local' : 'https',
        status: 'needs_reconciliation', result: 'answer', executionAttempts});
      assert.equal(org.seen.length, trafficAfterCut);
      assert.deepEqual(org.records(), expectedRecords);
    });
  }
}

export function registerSalesforceWireAndPolicyTests() {
  test('a changed Salesforce Site binding after approval is refused before provider I/O', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-changed-site-after-approval');
    const {hostInput, open, org, writes} = fixture;
    await stopAfterApproval(fixture);
    const traffic = org.seen.length;
    const sitePath = join(dirname(hostInput.accountPath), 'salesforce-site.json');
    const site = JSON.parse(await readFile(sitePath, 'utf8'));
    assert.equal(typeof site.siteKey, 'string');
    await writeFile(sitePath, canonicalJson({...site, siteKey: site.siteKey + '-changed'}));

    await assert.rejects(open('https'), {code: 'LocalHostOpeningUnavailable'});
    assert.deepEqual(writes(), []);
    assert.equal(org.seen.length, traffic);
  });

  test('adopted Salesforce multi-select UPDATE preserves exact PATCH bytes and cold Result', async t => {
    const rows = [
      {id: 'a00000000000001', choices: ['red', '東京', 'red']},
      {id: 'a00000000000002', choices: ['', 'a', '', '']},
      {id: 'a00000000000003', choices: []},
      {id: 'a00000000000004', choices: null},
    ];
    const fields = ['Choices__c'];
    const fixture = await holdAdoptedSalesforceUpdate(t, 'multi-select-update', {
      effectFields: fields,
      sourceProvider: {multiPicklistFields: true, patchFields: fields,
        storedRecords: fourRecords.map(record => ({...record, Choices__c: 'old;元'}))},
      valuesProgram: mapping => JSON.stringify(
        multiSelectSalesforceUpdateProgram(`connector://crm-main/${resource}`, mapping, rows)),
    });
    const {held, hostInput, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    const state = await original.reconcile();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path?.split('/').at(-1), body]), [
      ['PATCH', 'a00000000000001', '{"Choices__c":"red;東京;red"}'],
      ['PATCH', 'a00000000000002', '{"Choices__c":";a;;"}'],
      ['PATCH', 'a00000000000003', '{"Choices__c":""}'],
      ['PATCH', 'a00000000000004', '{"Choices__c":null}'],
    ]);
    assert.deepEqual(await original.result('answer').all(), rows);
    const traffic = org.seen.length;
    await resumed.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'succeeded', rows, result: 'answer'});
    assert.equal(org.seen.length, traffic);
  });

  for (const {name, originalFields, changes, describe, decimal, expected} of [
    {name: 'geolocation', describe: {geolocationFields: true}, decimal: true,
      originalFields: {Location__Latitude__s: numberText('37.5'), Location__Longitude__s: numberText('-122.25')},
      changes: {Location__Latitude__s: '37.750000000000000', Location__Longitude__s: '-122.500000000000000'},
      expected: '{"Location__Latitude__s":37.750000000000000,"Location__Longitude__s":-122.500000000000000}'},
    {name: 'standard-address', describe: {addressFields: true}, decimal: false,
      originalFields: {BillingCity: 'old city', BillingStreet: 'old street'},
      changes: {BillingCity: '東京', BillingStreet: 'line 1\nline 2'},
      expected: '{"BillingCity":"東京","BillingStreet":"line 1\\nline 2"}'},
    {name: 'custom-address', describe: {addressFields: true, addressCustom: true}, decimal: false,
      originalFields: {Address__CountryCode__s: 'JP', Address__StateCode__s: '13'},
      changes: {Address__CountryCode__s: 'JP', Address__StateCode__s: '13'},
      expected: '{"Address__CountryCode__s":"JP","Address__StateCode__s":"13"}'},
  ]) test(`adopted Salesforce UPDATE preserves ${name} component wire values`, async t => {
    const id = storedRecords[0]!.Id;
    const fields = Object.keys(changes);
    const rows = [{id, ...changes}];
    const fixture = await holdAdoptedSalesforceUpdate(t, `${name}-components-update`, {
      effectFields: fields,
      sourceProvider: {...describe, patchFields: fields,
        storedRecords: [{...storedRecords[0]!, ...originalFields}]},
      valuesProgram: mapping => {
        const column = decimal
          ? {type: 'decimal', precision: 18, scale: 15, nullable: false} as const
          : {type: 'string', nullable: false} as const;
        const schema = {id: {type: 'string', nullable: false} as const,
          ...Object.fromEntries(fields.map(field => [field, column]))};
        return JSON.stringify(effectProgram({save: {update: {
          target: `connector://crm-main/${resource}`, mapping, from: {result: 'rows'},
          id: 'id', set: Object.fromEntries(fields.map(field => [field, {field}]))}}}, rows, schema));
      },
    });
    const {held, hostInput, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    const state = await original.reconcile();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path?.split('/').at(-1), body]),
      [['PATCH', id, expected]]);
    assert.deepEqual(await original.result('answer').all(), rows);
    const traffic = org.seen.length;
    await resumed.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'succeeded', rows, result: 'answer'});
    assert.equal(org.seen.length, traffic);
  });

  for (const kind of ['temporal', 'double', 'currency', 'percent'] as const) {
    test(`adopted Salesforce UPDATE preserves approved ${kind} scalar wire values`, async t => {
      const ids = ['a00000000000001', 'a00000000000002'];
      const temporal = kind === 'temporal';
      const fields = temporal ? temporalSalesforceUpdateFields : ['Amount__c'];
      const dates = [
        {id: ids[0]!, due: '2024-06-01', at: '2024-06-01T09:30:00.000Z'},
        {id: ids[1]!, due: '4000-12-31', at: '1700-01-01T00:00:00.000Z'},
      ];
      const amounts = [{id: ids[0]!, amount: '9999999999999.99'}, {id: ids[1]!, amount: '-0.10'}];
      const fixture = await holdAdoptedSalesforceUpdate(t, `${kind}-scalar-update`, {
        effectFields: fields,
        sourceProvider: {
          ...(temporal ? {temporalFields: true} : {numberFields: true, numberNativeType: kind}),
          patchFields: fields,
          storedRecords: storedRecords.slice(0, 2).map(record => ({
            ...record, ...(temporal ? temporalValues[1] : {Amount__c: numberText('1.2345678E7')}),
          })),
        },
        valuesProgram: mapping => {
          const target = `connector://crm-main/${resource}`;
          return JSON.stringify(temporal ? temporalSalesforceUpdateProgram(target, mapping, dates)
            : effectProgram({save: {update: {target, mapping, from: {result: 'rows'},
              id: 'id', set: {Amount__c: {field: 'amount'}}}}}, amounts,
            {id: {type: 'string', nullable: false},
              amount: {type: 'decimal', precision: 15, scale: 2, nullable: false}}));
        },
      });
      const {held, hostInput, open, org, run, writes} = fixture;
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      const resumed = await open();
      const original = await resumed.client.attach(run.ref);
      const state = await original.reconcile();
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      const bodies = temporal ? [
        '{"Due_At__c":"2024-06-01T09:30:00.000Z","Due_Date__c":"2024-06-01"}',
        '{"Due_At__c":"1700-01-01T00:00:00.000Z","Due_Date__c":"4000-12-31"}',
      ] : ['{"Amount__c":9999999999999.99}', '{"Amount__c":-0.10}'];
      assert.deepEqual(writes().map(({method, path, body}) => [method, path?.split('/').slice(-2).join('/'), body]),
        ids.map((id, index) => ['PATCH', `${resource}/${id}`, bodies[index]]));
      const rows = temporal ? dates : amounts;
      assert.deepEqual(await original.result('answer').all(), rows);
      const traffic = org.seen.length;
      await resumed.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: 'local', status: 'succeeded', rows, result: 'answer'});
      assert.equal(org.seen.length, traffic);
    });
  }

  for (const {label, choices, representable} of [
    {label: 'a singleton empty item', choices: [''], representable: false},
    {label: 'a separator inside an item', choices: ['a;b'], representable: false},
    {label: 'representable items', choices: ['red', '東京', 'red'], representable: true},
  ]) test(`adopted Salesforce checks multi-select UPDATE before sending: ${label}`, async t => {
    const fields = ['Choices__c'];
    const {hostInput, mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
      effectFields: fields,
      sourceProvider: {multiPicklistFields: true, patchFields: fields,
        storedRecords: storedRecords.map(record => ({...record, Choices__c: 'old;元'}))},
    });
    const {client, close} = await open();
    const program = multiSelectSalesforceUpdateProgram(`connector://crm-main/${resource}`, mapping.mappingRef, [
      {id: 'a00000000000001', choices},
    ]);
    const submissionRef = client.newSubmission({nonce: `salesforce-multi-select-${representable ? 'valid' : 'invalid'}`});
    const run = await client.run(JSON.stringify(program), {format: 'json', submissionRef});
    if (representable) {
      const held = await run.status();
      assert.equal(held.status, 'waiting_checkpoint');
      assert.ok(held.checkpoint);
      await updateCheckpoint(client, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      await close();
    } else {
      const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed');
      assert.deepEqual(failed.terminal_error, {code: 'ACTQL_E_EFFECT_WRITE_VALUE_REFUSED',
        message: 'The Effect write refused field Choices__c (format, expected array)'});
      assert.equal(failed.result_available, false);
      assert.deepEqual((await client.checkpoints()).items, []);
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      await close();
      const traffic = org.seen.length;
      const pid = await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: failed.run_id,
        transport: 'local', status: 'failed', result: 'answer', code: 'ACTQL_E_EFFECT_WRITE_VALUE_REFUSED',
        terminalError: failed.terminal_error});
      assert.notEqual(pid, process.pid);
      assert.equal(org.seen.length, traffic);
    }
    assert.equal(org.seen.filter(({method}) => method === 'PATCH' || method === 'POST').length, 0);
  });

  for (const {label, due, at, message} of [
    {label: 'subsecond timestamp', due: '2024-06-01', at: '2024-06-01T09:30:00.500Z',
      message: 'The Effect write refused field Due_At__c (precision, expected timestamp)'},
    {label: 'date outside the provider range', due: '4001-01-01', at: '2024-06-01T09:30:00.000Z',
      message: 'The Effect write refused field Due_Date__c (range, expected date)'},
    {label: 'timestamp outside the provider range', due: '2024-06-01', at: '4000-12-31T00:00:01.000Z',
      message: 'The Effect write refused field Due_At__c (range, expected timestamp)'},
  ]) test(`adopted Salesforce refuses a ${label} before any UPDATE`, async t => {
    const {hostInput, mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
      effectFields: temporalSalesforceUpdateFields,
      sourceProvider: {temporalFields: true, patchFields: temporalSalesforceUpdateFields},
    });
    const {client, close} = await open();
    const program = temporalSalesforceUpdateProgram(`connector://crm-main/${resource}`, mapping.mappingRef, [
      {id: 'a00000000000001', due: '2024-06-02', at: '2024-06-02T00:00:00.000Z'},
      {id: 'a00000000000002', due, at},
    ]);
    const submissionRef = client.newSubmission({nonce: 'salesforce-temporal-refusal'});
    const run = await client.run(JSON.stringify(program), {format: 'json', submissionRef});
    const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(failed.status, 'failed');
    assert.deepEqual(failed.terminal_error, {code: 'ACTQL_E_EFFECT_WRITE_VALUE_REFUSED', message});
    assert.equal(failed.result_available, false);
    assert.deepEqual((await client.checkpoints()).items, []);
    await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    await close();
    const traffic = org.seen.length;
    const pid = await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: failed.run_id,
      transport: 'local', status: 'failed', result: 'answer', code: 'ACTQL_E_EFFECT_WRITE_VALUE_REFUSED',
      terminalError: failed.terminal_error});
    assert.notEqual(pid, process.pid);
    assert.equal(org.seen.length, traffic);
    assert.equal(org.seen.filter(({method}) => method === 'PATCH' || method === 'POST').length, 0);
  });

  test('Local Salesforce retains the applied UPDATE after its reply is lost and the process restarts', async t => {
    const id = 'a00000000000001';
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-local-lost', {
      initialTransport: 'local', valuesIds: [id], sourceProvider: {loseReplyAfterApply: [1]},
    });
    const {held, hostInput, open, org, run, signer, submissionRef, writes} = fixture;
    assert.ok(held.checkpoint);
    const reading = await open('local');
    const checkpoint = await updateCheckpoint(reading.client, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const answer = await signCheckpointAnswer(checkpoint, 'approved', signer);
    await reading.close();
    assert.deepEqual(writes(), []);

    const child = fork(fileURLToPath(import.meta.url), ['approve-local-update-with-lost-reply']);
    const closed = once(child, 'close');
    const reply = Promise.race([
      once(child, 'message').then(([reply]) => reply),
      closed.then(exit => {throw new Error(`Local approval process stopped before confirming closure: ${exit}`);}),
    ]);
    try {
      child.send({host: hostInput, ref: run.ref, answer});
      assert.deepEqual(await reply, ['committed']);
      assert.deepEqual(await closed, [0, null]);
    } finally {
      if (child.exitCode === null && child.signalCode === null) child.kill();
      await closed;
    }
    assert.equal(org.records()!.find(record => record.Id === id)?.Name, id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})],
    ]);
    const traffic = org.seen.length;

    const cold = await open('local');
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    const state = await saved.reconcile();
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.run_id, held.run_id);
    assert.deepEqual((await cold.client.resolveCheckpoints([answer])).results.map(result => result.status), ['duplicate']);
    await cold.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: 'local',
      status: 'needs_reconciliation', result: 'answer', physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  test('adopted Salesforce preserves approved decimal, timestamp and null update values across restarts', async t => {
    const exactName = 'e\u0301\r\nline\rreturn\n' + JSON.stringify({nested: 'e\u0301'});
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-typed', {
      effectFields: typedSalesforceUpdateFields,
      sourceProvider: {numberFields: true, temporalFields: true, patchFields: typedSalesforceUpdateFields,
        storedRecords: typedSalesforceUpdateRecords.map(record => ({...record}))},
      valuesProgram: mapping => typedSalesforceUpdateProgram(mapping, [
        {id: 'a00000000000001', amount: '12.50', at: '2024-06-01T09:30:00.000Z', name: exactName},
        {id: 'a00000000000002', amount: null, at: null, name: 'two'},
      ]),
    });
    const {held, open, org, run, submissionRef, writes} = fixture;
    assert.deepEqual(writes(), []);
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open('https');
    const attached = await resumed.client.attach(run.ref);
    const reconciled = await attached.reconcile();
    const done = await attached.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(reconciled.run_id, held.run_id);
    assert.equal(reconciled.status, 'succeeded');
    assert.equal(reconciled.control?.physical_stop, 'confirmed');
    assert.deepEqual(reconciled.control, done.control);
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.equal(done.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) =>
      [method, decodeURIComponent(path!.split('/').at(-1)!), body]).sort(), [
      ['PATCH', 'a00000000000001',
        `{"Amount__c":12.50,"Due_At__c":"2024-06-01T09:30:00.000Z","Name":${JSON.stringify(exactName)}}`],
      ['PATCH', 'a00000000000002',
        '{"Amount__c":null,"Due_At__c":null,"Name":"two"}'],
    ]);
    assert.deepEqual(org.records()!.map(record => [record.Id, record.Name, record.Due_At__c]), [
      ['a00000000000001', exactName, '2024-06-01T09:30:00.000Z'],
      ['a00000000000002', 'two', null],
    ]);
    const result = attached.result('answer');
    const description = await result.describe();
    const savedRows = await result.all();
    assert.deepEqual(savedRows.map(row => row.name), [exactName, 'two']);
    const traffic = org.seen.length;
    await resumed.close();
    await resumed.close();
    assert.equal(org.seen.length, traffic);

    const cold = await open('local');
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const coldState = await saved.status();
    assert.equal(coldState.status, 'succeeded');
    assert.equal(coldState.run_id, held.run_id);
    assert.deepEqual(coldState.control, done.control);
    assert.equal(coldState.revision, done.revision);
    const coldResult = saved.result('answer');
    assert.deepEqual(await coldResult.describe(), description);
    assert.deepEqual(await coldResult.all(), savedRows);
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    await cold.close();
    await verifyColdUpdate({host: fixture.hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'succeeded', rows: savedRows, result: 'answer', physicalStop: 'confirmed'});
    assert.equal(writes().length, 2);
    assert.equal(org.seen.length, traffic);
  });

  for (const transport of ['local', 'https'] as const) {
    for (const policy of ['halt', 'continue'] as const) {
      test(`an adopted Source-backed Salesforce UPDATE honors ${policy} after a definite row failure (${transport})`, async t => {
        const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-row-${policy}-${transport}`, {
          withSource: true, initialTransport: transport,
          sourceProvider: {rejectWrites: [2], storedRecords: fourRecords.map(record => ({...record}))},
          sourceProgram: policy === 'continue' ? {onItemFailure: 'continue'} : undefined,
        });
        const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
        const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
        assert.equal(queries().length, 1);
        const executionAttempts = await heldEffectComputeAttempts(fixture, transport);
        const signed = await stopAfterApproval(fixture);
        assert.deepEqual(writes(), []);

        const resumed = await open(transport);
        const attached = await resumed.client.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        const reconciled = await attached.reconcile();
        const failed = await attached.wait({signal: AbortSignal.timeout(12_000)});
        assert.equal(failed.status, 'failed', JSON.stringify(failed));
        assert.equal(failed.run_id, held.run_id);
        assert.equal(failed.result_available, false);
        assert.deepEqual(reconciled, failed);
        const requests = writes();
        assert.equal(requests.length, policy === 'halt' ? 2 : 3);
        const targets = requests.map(({method, path, body}) => {
          assert.equal(method, 'PATCH');
          const target = decodeURIComponent(path!.split('/').at(-1)!) as keyof typeof expectedBodies;
          assert.ok(Object.hasOwn(expectedBodies, target));
          assert.equal(body, expectedBodies[target]);
          return target;
        });
        assert.equal(new Set(targets).size, requests.length);
        assert.deepEqual(org.records(), fourRecords.map(record => {
          const target = record.Id as keyof typeof expectedBodies;
          const index = targets.indexOf(target);
          return index >= 0 && index !== 1 ? {...record, Name: JSON.parse(expectedBodies[target]).Name} : record;
        }));
        assert.equal(queries().length, 1);
        const traffic = org.seen.length;
        await resumed.close();

        const coldTransport = transport === 'local' ? 'https' : 'local';
        const cold = await open(coldTransport);
        const found = await cold.client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const saved = await cold.client.attach(run.ref);
        assert.deepEqual(await saved.reconcile(), failed);
        assert.deepEqual(await saved.status(), failed);
        await assert.rejects(saved.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
        await cold.close();
        await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: failed.run_id,
          transport: coldTransport, status: 'failed', result: 'updates', code: failed.terminal_error?.code,
          executionAttempts});
        assert.equal(org.seen.length, traffic);
      });
    }
  }

  for (const {title, initialTransport, orderUpdates} of [
    {title: 'an adopted Salesforce Source feeds the approved UPDATE on the same Run (local)', initialTransport: 'local'},
    {title: 'an adopted Salesforce Source feeds the approved UPDATE on the same Run (https)', initialTransport: 'https'},
    {title: 'an adopted Source-backed Salesforce UPDATE retains its ordered Result across restarts',
      initialTransport: 'https', orderUpdates: true},
  ] satisfies {title: string; initialTransport: Transport; orderUpdates?: boolean}[]) {
    test(title, async t => {
      const expectedResult = orderUpdates ? [...expectedUpdates].reverse() : expectedUpdates;
      const options = {withSource: true, initialTransport, sourceProgram: {orderUpdates}};
      const installation = await installSourceGrantFixture(t, options);
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-query-update-${initialTransport}`,
        options, installation);
      const {directory, document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
      assert.equal(queries().length, 1);
      assert.match(decodeURIComponent(queries()[0]!.path!), / FROM Test_Record__c(?:&|$)/u);
      assert.deepEqual(writes(), []);
      assert.deepEqual(org.records(), storedRecords);
      assert.equal(held.control?.physical_stop, 'confirmed');
      installation.assertReturnedSourceGrantsRetired();
      const waitingTraffic = org.seen.length;
      const observing = await open(initialTransport);
      let executionAttempts: readonly WireRunExecutionAttempt[];
      try {
        const original = await observing.client.attach(run.ref);
        assert.deepEqual(original.ref, run.ref);
        const waiting = await original.status();
        assert.equal(waiting.status, 'waiting_checkpoint');
        assert.equal(waiting.run_id, held.run_id);
        assert.equal(waiting.revision, held.revision);
        assert.deepEqual(waiting.control, held.control);
        assert.deepEqual(waiting.checkpoint, held.checkpoint);
        executionAttempts = await effectComputeAttempts(original);
      } finally {
        await observing.close();
      }
      assert.equal(org.seen.length, waitingTraffic);
      const signed = await stopAfterApproval(fixture);
      assert.equal(queries().length, 1);
      assert.deepEqual(writes(), []);

      const resumed = await open();
      const sameRun = await resumed.client.attach(run.ref);
      assert.deepEqual(sameRun.ref, run.ref);
      assert.equal((await sameRun.status()).run_id, held.run_id);
      await sameRun.reconcile();
      const terminal = await sameRun.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
      assert.equal(terminal.run_id, held.run_id);
      assert.equal(queries().length, 1);
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
        expectedUpdates.map(({Id, next_name}) =>
          ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
      assert.deepEqual(org.records(), expectedOrgAfterSuccess);
      assert.deepEqual(await sameRun.result('updates').all(), expectedResult);
      assert.deepEqual((await sameRun.explain()).execution_attempts, executionAttempts);
      const traffic = org.seen.length;
      const repeated = await resumed.client.run(document, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      const replay = await resumed.client.resolveCheckpoints(signed);
      assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
      await resumed.close();

      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: terminal.run_id,
        transport: initialTransport === 'local' ? 'https' : 'local', status: 'succeeded', rows: expectedResult,
        executionAttempts});
      installation.assertReturnedSourceGrantsRetired();
      assert.equal(org.seen.length, traffic);
      await assertNoLegacyModelDatabases(directory);
    });
  }
  test('a coinstalled Salesforce Source and Effect admit the same Site and Catalog before provider I/O', async t => {
    const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true});
    await checkAdoptedSalesforceIdentities(fixture, 'verified');
  });

  test('equal coinstalled Salesforce Catalogs cannot mask another adopted Site binding', async t => {
    const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true, conflictingSite: true});
    await checkAdoptedSalesforceIdentities(fixture, 'ConnectorBinding');
  });

  test('adopted Salesforce Source and Effect on the same Site reject unequal Catalogs before provider I/O', async t => {
    const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true, conflictingCatalog: true});
    await checkAdoptedSalesforceIdentities(fixture, 'ConflictingSelector', 2);
  });

  for (const transport of ['local', 'https'] as const) {
    for (const policy of ['halt', 'continue'] as const) {
      test(`a lost second adopted Salesforce UPDATE reply honors ${policy} over ${transport}`, async t => {
        const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-lost-second-${policy}-${transport}`, {
          withSource: true, initialTransport: transport,
          sourceProvider: {loseReplyAfterApply: [2], storedRecords: fourRecords.map(record => ({...record}))},
          sourceProgram: policy === 'continue' ? {onItemFailure: 'continue'} : undefined,
        });
        const {document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
        const queries = () => org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?'));
        const targets = Object.entries(expectedBodies).map(([id, body]) => ({id, body,
          path: `/services/data/v62.0/sobjects/${resource}/${id}`}));
        const expectedSends = policy === 'halt' ? [1, 1, 0] : [1, 1, 1];
        assert.equal(targets.length, expectedSends.length);
        assert.equal(queries().length, 1);
        const executionAttempts = await heldEffectComputeAttempts(fixture, transport);
        const signed = await stopAfterApproval(fixture);
        assert.deepEqual(writes(), []);

        const resumed = await open(transport);
        const attached = await resumed.client.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        const signal = AbortSignal.timeout(12_000);
        await attached.reconcile({signal}).catch((issue: {code?: string}) => {
          if (issue?.code !== 'RunStateObservationUnavailable') throw issue;
        });
        const uncertain = await attached.wait({signal});
        assert.equal(uncertain.status, 'needs_reconciliation', JSON.stringify(uncertain));
        assert.equal(uncertain.run_id, held.run_id);
        assert.equal(uncertain.result_available, false);
        const requests = writes();
        assert.equal(queries().length, 1);
        const traffic = org.seen.length;
        await resumed.close();

        const cold = await open(transport === 'local' ? 'https' : 'local');
        const found = await cold.client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const saved = await cold.client.attach(run.ref);
        assert.deepEqual(saved.ref, run.ref);
        assert.deepEqual(await saved.status(), uncertain);
        assert.equal((await saved.reconcile()).status, 'needs_reconciliation');
        await assert.rejects(saved.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        const replay = await cold.client.run(document, {format: 'json', submissionRef});
        assert.deepEqual(replay.ref, run.ref);
        const duplicate = await cold.client.resolveCheckpoints(signed);
        assert.deepEqual(duplicate.results.map(result => result.status), ['duplicate']);
        assert.deepEqual(await saved.status(), uncertain);
        await cold.close();
        const coldInput: ColdUpdate = {host: hostInput, ref: run.ref, expectedRunId: uncertain.run_id,
          transport: transport === 'local' ? 'https' : 'local', status: 'needs_reconciliation', executionAttempts};
        await verifyColdUpdate(coldInput);
        if (policy === 'halt') {
          const sameEntrance = {...coldInput, transport,
            unresolvedEffect: {submissionRef, recordedState: uncertain, effectNames: ['save']}};
          const first = await verifyColdUpdate(sameEntrance);
          const second = await verifyColdUpdate(sameEntrance);
          assert.equal(new Set([process.pid, first, second]).size, 3);
          assert.equal(writes().length, 2, '[check-mutation:effect-no-resend]');
        }
        assert.equal(org.seen.length, traffic);
        if (policy === 'halt' && transport === 'https') {
          await damageRetainedEffectResult(hostInput.directory, run.ref.runDefinitionCid, 'altered');
          await verifyColdUpdate(coldInput);
          assert.equal(org.seen.length, traffic);
        }
        assert.deepEqual(targets.map(({path}) => requests.filter(request => request.path === path).length), expectedSends);
        const sent = targets.filter((_, index) => expectedSends[index] === 1);
        assert.deepEqual(requests.map(({method, path, body}) => [method, path, body]),
          sent.map(({path, body}) => ['PATCH', path, body]));
        assert.deepEqual(org.records(), fourRecords.map(record => {
          const applied = sent.find(({id}) => id === record.Id);
          return applied === undefined ? record : {...record, Name: JSON.parse(applied.body).Name};
        }));
      });
    }
  }

  for (const conflictingSite of [false, true]) {
    test(`Salesforce checks the second Source against the Effect after an unrelated Site (conflict=${conflictingSite})`, async t => {
      const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true, otherSourceFirst: true, conflictingSite});
      await checkAdoptedSalesforceIdentities(fixture, conflictingSite ? 'ConnectorBinding' : 'verified');
    });
  }
}
