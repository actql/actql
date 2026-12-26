// Public SDK consumer fixture. The original Host supplies every Run, Review,
// approval and Effect owner. A case supplies independent Program/value oracles;
// it cannot supply a claim, current decision, credential or replacement Run.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import type {CheckpointSummary, Client, Execution, RunReference, RunState} from '@actql/sdk';
import {maxRecordUpdateFixtureTextUnits, recordUpdateFixtureSeed} from './cases.mjs';
import type {RecordApprovalFixtureState, RecordMutationFixtureSeed} from './cases.mjs';

type Data = Record<string, unknown>;
type Program = {
  document: string;
  format: Extract<Parameters<Client['startSource']>[1]['format'], 'aql' | 'sql' | 'json' | 'yaml'>;
  resultName: string;
  parameterDeclarations: Data;
  parameters: Data;
};
type ReviewOracle = {target: string; identity: unknown} & (
  {kind?: undefined; before: Data; changes: Data} |
  {kind: 'upsert'; before: Data | null; changes: Data} |
  {kind: 'delete'; before: Data; changes?: never});
type ReviewKind = 'create' | 'update' | 'delete' | 'upsert';
type ReviewRow = {identity: unknown; before: Data | null; changes?: Data};
type ReviewCollection = {effects: readonly {
  effectId: string; kind: ReviewKind; target: string; rows: readonly ReviewRow[];
}[]};
type ReplyLossStatus = 'succeeded' | 'needs_reconciliation';
type ReplyLossExpectation = Readonly<{approveStatus: ReplyLossStatus; lookupStatus: ReplyLossStatus}>;
type OrderedRecordFixture = {
  connection: string;
  projectFiles: Record<string, string>;
  expectedData: string;
  controls: readonly {resource: string; key: readonly (string | number | boolean)[]}[];
  expectedWrites: number;
};
export type AuthoredRecordApprovalCase = {
  name: string;
  effect: Program & {expectedRows: readonly Data[]; additionalResults?: Record<string, readonly Data[]>};
  read: Program & {beforeRows: readonly Data[]; afterRows: readonly Data[]};
  review: ReviewOracle | ReviewCollection;
  collection?: OrderedRecordFixture;
  fixture?: {
    seed: RecordMutationFixtureSeed;
    expected: {before: RecordApprovalFixtureState; after: RecordApprovalFixtureState};
    faults?: readonly {kind: 'apply-then-lose-reply'; expected: ReplyLossExpectation}[];
    schema?: {sourceRef: string; sourceViewContractCid: string; carrierSchemaContractCid: string};
  };
};
type Captured = {binding: unknown; ref: RunReference; runId: string; checkpointId: string;
  summary: CheckpointSummary; reviewBase64: string};
type ReadReceipt = (name: string) => unknown;
type SaveReceipt = (name: string, value: Data) => unknown;
type ApprovalClient = Pick<Client, 'startSource' | 'attach' | 'checkpoints' | 'reviewCheckpoint' | 'close'>;
type ResolveCheckpoint<C> = (client: C, captured: Captured) => ReturnType<Client['resolveCheckpoints']>;
type PhaseOptions<C extends ApprovalClient> = {
  phase: string;
  client: C;
  definition?: AuthoredRecordApprovalCase;
  createDefinition?: () => AuthoredRecordApprovalCase;
  load: ReadReceipt;
  save: SaveReceipt;
  approve?: ResolveCheckpoint<C>;
  reject?: ResolveCheckpoint<C>;
  observeClose?: (observation: Data) => unknown;
  replyLossExpectation?: ReplyLossExpectation;
  requireSignedApproval?: boolean;
  decision?: 'approved' | 'rejected';
};
type UncheckedReview = {
  version: unknown; review_projection_cid: unknown; effect_preview_cid: unknown;
  authority_scope_cid: unknown; approval_claims: unknown;
  displayed_scope: {effects: readonly {effect_id: unknown; kind: unknown; target: unknown; count: unknown}[]};
  displayed_rows: readonly {
    effect_id: unknown;
    target_row_identity: unknown;
    preview_strength: unknown;
    row_preview_cid: string;
    target_guard: {state: unknown; version_cid: string};
    before: {state: unknown; value: Data};
    intended_changes: unknown;
    after: unknown;
  }[];
};

const sha256 = (text: string) => createHash('sha256').update(text).digest('hex');
const cid = /^sha256:[0-9a-f]{64}$/u;
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const object = (value: unknown): value is Data => value !== null && typeof value === 'object' && !Array.isArray(value);
const closed = (value: unknown, keys: readonly string[]): value is Data => object(value) && Object.keys(value).length === keys.length &&
  keys.every(key => Object.hasOwn(value, key));
const hasExternalParameterDeclarations = (format: Program['format']) => format === 'aql' || format === 'sql';

function assertReviewCollection(value: unknown) {
  assert(closed(value, ['effects']) && Array.isArray(value.effects) && value.effects.length > 0);
  const ids = new Set<string>();
  for (const effect of value.effects) {
    assert(closed(effect, ['effectId', 'kind', 'target', 'rows']) && text(effect.effectId) && text(effect.target));
    assert(!ids.has(effect.effectId), 'Duplicate original Effect member');
    ids.add(effect.effectId);
    const kind = effect.kind;
    assert(kind === 'create' || kind === 'update' || kind === 'delete' || kind === 'upsert');
    assert(Array.isArray(effect.rows) && effect.rows.length > 0);
    for (const row of effect.rows) {
      assert(closed(row, kind === 'delete' ? ['identity', 'before'] : ['identity', 'before', 'changes']));
      if (kind === 'create') assert.equal(row.before, null);
      else if (kind !== 'upsert' || row.before !== null) assert(object(row.before) && Object.keys(row.before).length > 0);
      if (kind !== 'delete') assert(object(row.changes) && Object.keys(row.changes).length > 0);
    }
  }
}

export function admitAuthoredRecordApprovalCase(value: unknown) {
  const fields = ['document', 'format', 'resultName', 'parameterDeclarations', 'parameters'];
  const rows = (value: unknown) => Array.isArray(value) && value.every(object);
  assert(object(value));
  const fixture = Object.hasOwn(value, 'fixture');
  const collection = Object.hasOwn(value, 'collection');
  assert(closed(value, ['name', 'effect', 'read', 'review',
    ...(fixture ? ['fixture'] : []), ...(collection ? ['collection'] : [])]));
  const {effect, read, review} = value as Data & {review?: Data};
  assert(object(effect));
  const additional = Object.hasOwn(effect, 'additionalResults');
  assert(closed(effect, [...fields, 'expectedRows', ...(additional ? ['additionalResults'] : [])]));
  assert(closed(read, [...fields, 'beforeRows', 'afterRows']));
  assert([effect, read].every(program => object(program.parameterDeclarations) && object(program.parameters)));
  assert(rows(effect.expectedRows) && rows(read.beforeRows) && rows(read.afterRows));
  assert(!additional || object(effect.additionalResults) && Object.values(effect.additionalResults).every(rows));
  if (object(review) && Object.hasOwn(review, 'effects')) {
    assert(!fixture, 'The single-record seed cannot admit a collection of Effect members');
    return retainCase(value);
  }
  assert(!collection, 'An ordered fixture requires the original Effect member collection');
  const keyed = review?.kind === 'upsert', deleting = review?.kind === 'delete';
  assert(closed(review, deleting ? ['kind', 'target', 'identity', 'before']
    : ['target', 'identity', 'before', 'changes', ...(keyed ? ['kind'] : [])]));
  assert(object(review.before) || keyed && review.before === null);
  assert(deleting || object(review.changes) && Object.keys(review.changes).length > 0);
  assert(!deleting || fixture, 'A DELETE case requires independent provider state');
  if (fixture) {
    assert(object(value.fixture));
    const {seed, expected, schema} = value.fixture;
    const scheduled = Object.hasOwn(value.fixture, 'faults');
    const pinnedSchema = Object.hasOwn(value.fixture, 'schema');
    assert(closed(value.fixture, ['seed', 'expected', ...(scheduled ? ['faults'] : []), ...(pinnedSchema ? ['schema'] : [])]));
    if (pinnedSchema) {
      assert(closed(schema, ['sourceRef', 'sourceViewContractCid', 'carrierSchemaContractCid']));
      assert(text(schema.sourceRef) && schema.sourceRef.startsWith('connector://') &&
        [schema.sourceViewContractCid, schema.carrierSchemaContractCid].every(value => typeof value === 'string' && cid.test(value)));
    }
    assert(closed(seed, ['recordId', 'controlId', 'previousName', 'controlName', ...(keyed ? ['key'] : [])]));
    if (keyed) {
      assert(text(seed.key) && seed.key.isWellFormed() && seed.key.length <= maxRecordUpdateFixtureTextUnits);
      assert.equal(seed.previousName === null, review.before === null);
    }
    const original = recordUpdateFixtureSeed(seed, {allowAbsent: keyed});
    assert(closed(expected, ['before', 'after']));
    for (const [state, absent] of [[expected.before, original.target === null], [expected.after, deleting]]) {
      assert(closed(state, ['target', 'control']));
      const row = (value: unknown) => closed(value, ['id', 'name']) && text(value.id) && typeof value.name === 'string';
      assert(row(state.control));
      assert(absent ? state.target === null : row(state.target));
    }
    if (scheduled) {
      const {faults} = value.fixture;
      assert(Array.isArray(faults) && faults.length <= 1);
      for (const fault of faults) {
        assert(closed(fault, ['kind', 'expected']) && fault.kind === 'apply-then-lose-reply');
        assert(recordApprovalReplyLossExpectation(fault.expected) !== undefined);
      }
    }
  }
  return retainCase(value);
}

// Trusted fixture expectation, never a Program option or a permission decision.
// Each selected provider capability supplies its own two independent outcomes.
export function recordApprovalReplyLossExpectation(value: unknown) {
  if (value === undefined) return undefined;
  assert(value && typeof value === 'object' && !Array.isArray(value));
  assert.deepEqual(Object.keys(value).sort(), ['approveStatus', 'lookupStatus']);
  for (const status of [(value as ReplyLossExpectation).approveStatus, (value as ReplyLossExpectation).lookupStatus]) {
    assert(['succeeded', 'needs_reconciliation'].includes(status));
  }
  return Object.freeze({approveStatus: (value as ReplyLossExpectation).approveStatus,
    lookupStatus: (value as ReplyLossExpectation).lookupStatus});
}

export function recordApprovalReplyLossExpectationFromEnvironment(env = process.env) {
  const wire = env.ACTQL_RECORD_APPROVAL_REPLY_LOSS_EXPECTATION;
  if (wire === undefined) return undefined;
  assert.equal(typeof wire, 'string');
  assert(wire.length > 0 && wire.length <= 256);
  return recordApprovalReplyLossExpectation(JSON.parse(wire));
}

function retainCase(original: unknown) {
  // Snapshot only fixture DATA before the first public await. Caller mutation
  // must not turn a returned product value into a new expected-value oracle.
  const value = structuredClone(original) as AuthoredRecordApprovalCase;
  assert(text(value?.name));
  for (const program of [value.effect, value.read]) {
    assert(text(program?.document) && ['aql', 'sql', 'json', 'yaml'].includes(program.format));
    assert(text(program.resultName));
    assert(program.parameterDeclarations && typeof program.parameterDeclarations === 'object');
    assert(hasExternalParameterDeclarations(program.format) || Object.keys(program.parameterDeclarations).length === 0,
      'JSON and YAML declare parameters inside the Program');
    assert(program.parameters && typeof program.parameters === 'object');
  }
  assert(Array.isArray(value.effect.expectedRows));
  if (value.effect.additionalResults !== undefined) {
    assert(value.effect.additionalResults && typeof value.effect.additionalResults === 'object');
    for (const [name, rows] of Object.entries(value.effect.additionalResults)) {
      assert(text(name) && name !== value.effect.resultName && Array.isArray(rows));
    }
  }
  assert(Array.isArray(value.read.beforeRows) && Array.isArray(value.read.afterRows));
  if (object(value.review) && Object.hasOwn(value.review, 'effects')) {
    assertReviewCollection(value.review);
    assert(value.fixture === undefined, 'The single-record seed cannot admit a collection of Effect members');
    if (value.collection !== undefined) {
      const fixture = value.collection;
      assert(closed(fixture, ['connection', 'projectFiles', 'expectedData', 'controls', 'expectedWrites']));
      assert(text(fixture.connection) && text(fixture.expectedData));
      assert(Number.isSafeInteger(fixture.expectedWrites) && fixture.expectedWrites > 0);
      assert(object(fixture.projectFiles));
      const files = ['actql.config.json', 'connectors.json', 'mock/catalog.json', 'mock/data.json'];
      if (Object.hasOwn(fixture.projectFiles, 'model-tasks.json')) files.push('model-tasks.json');
      assert(closed(fixture.projectFiles, files) && files.every(name => text(fixture.projectFiles[name])));
      assert(Array.isArray(fixture.controls) && fixture.controls.length > 0);
      for (const control of fixture.controls) {
        assert(closed(control, ['resource', 'key']) && text(control.resource));
        assert(Array.isArray(control.key) && control.key.length > 0 && control.key.every(value =>
          typeof value === 'string' || Number.isSafeInteger(value) || typeof value === 'boolean'));
      }
    }
    return value;
  }
  assert(value.collection === undefined);
  assert(value.review && !('effects' in value.review) && text(value.review.target));
  assert(Object.hasOwn(value.review, 'identity'));
  assert(value.review.kind === 'upsert' && value.review.before === null ||
    object(value.review.before) && Object.keys(value.review.before).length > 0);
  assert(value.review.kind === 'delete' || value.review.changes);
  return value;
}

function binding(value: AuthoredRecordApprovalCase) {
  const {document: effect, ...effectInput} = value.effect;
  const {document: read, ...readInput} = value.read;
  return {caseName: value.name, effectSha256: sha256(effect), readSha256: sha256(read),
    effect: effectInput, read: readInput, review: value.review,
    ...(value.fixture === undefined ? {} : {fixture: value.fixture}),
    ...(value.collection === undefined ? {} : {collection: value.collection})};
}

export function checkReview(review: UncheckedReview, summary: CheckpointSummary, ref: RunReference, expected: ReviewOracle | ReviewCollection) {
  assert.equal(review.version, 'actql-review-projection/0.1');
  assert.equal(review.review_projection_cid, summary.reviewProjectionCid);
  assert.equal(review.effect_preview_cid, summary.requiredArtifact!.cid);
  assert.equal(review.authority_scope_cid, ref.authorityScopeCid);
  assert.deepEqual(review.approval_claims, summary.requirements);
  if ('effects' in expected) {
    assert.deepEqual(review.displayed_scope.effects.map(({effect_id, kind, target, count}) => ({effect_id, kind, target, count})),
      expected.effects.map(effect => ({effect_id: effect.effectId, kind: effect.kind, target: effect.target, count: effect.rows.length})));
    let offset = 0;
    for (const effect of expected.effects) {
      for (const wanted of effect.rows) {
        const row = review.displayed_rows[offset++];
        assert.equal(row?.effect_id, effect.effectId, 'Expected the original ordered Effect row');
        checkReviewRow(row, wanted, effect.kind, true);
      }
    }
    assert.equal(review.displayed_rows.length, offset);
    return;
  }
  const kind = expected.kind ?? 'update';
  assert.deepEqual(review.displayed_scope.effects.map(({kind, target, count}) =>
    ({kind, target, count})), [{kind, target: expected.target, count: 1}]);
  assert.equal(review.displayed_rows.length, 1);
  checkReviewRow(review.displayed_rows[0], expected, kind, false);
}

function checkReviewRow(row: UncheckedReview['displayed_rows'][number], expected: ReviewRow,
  kind: ReviewKind, completeBefore: boolean,
) {
  assert.deepEqual(row.target_row_identity, expected.identity);
  assert.equal(row.preview_strength, 'full_diff');
  assert.match(row.row_preview_cid, cid);
  if (expected.before === null) {
    assert.deepEqual(row.target_guard, {state: 'not_applicable'});
    assert.deepEqual(row.before, {state: 'absent'});
  } else {
    assert.equal(row.target_guard.state, 'version');
    assert.match(row.target_guard.version_cid, cid);
    assert.equal(row.before.state, 'present');
    if (completeBefore) assert.deepEqual(row.before.value, expected.before);
    else for (const [field, value] of Object.entries(expected.before))
      assert.deepEqual(row.before.value[field], value, 'Independent original field: ' + field);
  }
  if (kind === 'delete') {
    assert.deepEqual(row.before.value, expected.before);
    assert.deepEqual(row.intended_changes, {state: 'not_applicable'});
    assert.deepEqual(row.after, {state: 'absent'});
  } else {
    assert.deepEqual(row.intended_changes, {state: 'present', value: expected.changes});
    assert.deepEqual(row.after, row.intended_changes);
  }
}

async function readAdditionalResults(run: Execution, effect: AuthoredRecordApprovalCase['effect']) {
  const retained: Record<string, Awaited<ReturnType<ReturnType<Execution['result']>['all']>>> = {};
  for (const [name, expected] of Object.entries(effect.additionalResults ?? {})) {
    const rows = await run.result(name).all();
    assert.deepEqual(rows, expected, 'Independent original Result: ' + name);
    retained[name] = rows;
  }
  return retained;
}

function sourceProgramOptions(program: Program) {
  return {format: program.format, parameters: program.parameters,
    ...(Object.keys(program.parameterDeclarations).length === 0 ? {} : {parameterDeclarations: program.parameterDeclarations})};
}

async function readOriginal(client: ApprovalClient, program: Program,
    phase: 'before' | 'after' | 'after-reject', expectedRows: readonly Data[], save: SaveReceipt) {
  const run = await client.startSource(program.document, sourceProgramOptions(program));
  await save(phase + '-ref', {ref: run.ref});
  assert.equal((await run.wait()).status, 'succeeded');
  const rows = await run.result(program.resultName).all();
  assert.deepEqual(rows, expectedRows);
  await save(phase, {ref: run.ref, rows});
}

async function saveRunObservation(save: SaveReceipt, name: string, run: Execution, state: RunState) {
  // Only the original returned public reply: never a private cause, a second
  // status request, or a synthesized observation when the original await threw.
  const issue = state.terminal_error;
  await save(name, {ref: run.ref, status: state.status,
    ...(issue === undefined ? {} : {terminal_error: {
      code: issue.code.slice(0, 1024), message: issue.message.slice(0, 1024)},
      terminal_error_truncated: issue.code.length > 1024 || issue.message.length > 1024})});
}

// One invocation is one existing phase. The external ordinary consumer owns
// the separate processes, fresh installation/state, provider snapshot and alive
// FD observations. This helper does not infer cleanup ACK from process exit.
export async function runRecordUpdateApprovalPhase<C extends ApprovalClient>({phase, client,
  definition, createDefinition, load, save, approve, reject, observeClose, replyLossExpectation,
  requireSignedApproval, decision = 'approved'}: PhaseOptions<C>) {
  let failed = false, primary;
  try {
    assert(['approved', 'rejected'].includes(decision));
    const rejecting = decision === 'rejected';
    assert(['capture', rejecting ? 'reject' : 'approve', 'recover'].includes(phase));
    // A connected consumer can still reject its authored case. Keep that
    // synchronous construction inside the same failure/close lifetime.
    if (createDefinition !== undefined) {
      assert.equal(typeof createDefinition, 'function');
      assert.equal(definition, undefined, 'Supply one original case entrance');
      definition = createDefinition();
    }
    const loss = recordApprovalReplyLossExpectation(replyLossExpectation);
    assert(!rejecting || loss === undefined, 'A rejected case cannot enter the apply-then-lose-reply fixture');
    const value = retainCase(definition), originalBinding = {...binding(value),
      ...(rejecting ? {decision} : {}),
      ...(loss === undefined ? {} : {replyLossExpectation: loss})};
    if (phase === 'capture') {
      const program = value.effect;
      const run = await client.startSource(program.document, {...sourceProgramOptions(program), stopBefore: 'commit'});
      // Persist the actual public reference before the first wait can fail.
      await save('submitted', {binding: originalBinding, ref: run.ref});
      const state = await run.wait();
      await saveRunObservation(save, 'capture-wait', run, state);
      assert.equal(state.status, 'waiting_checkpoint', state.terminal_error?.code);
      const page = await client.checkpoints({checkpointId: state.checkpoint!.id});
      assert.equal(page.items.length, 1);
      const summary = page.items[0];
      assert.equal(summary.checkpointCid, state.checkpoint!.checkpoint_cid);
      const review = await client.reviewCheckpoint(summary);
      checkReview(JSON.parse(Buffer.from(review.bytes).toString('utf8')), summary, run.ref, value.review);
      await readOriginal(client, value.read, 'before', value.read.beforeRows, save);
      await save('captured', {binding: originalBinding, ref: run.ref,
        runId: state.run_id, checkpointId: state.checkpoint!.id, summary,
        reviewBase64: Buffer.from(review.bytes).toString('base64')});
    } else {
      const captured = (await load('captured')) as Captured;
      assert.deepEqual(captured.binding, originalBinding, 'Reopen the same Program, parameters and independent oracle');
      const run = await client.attach(captured.ref);
      assert.deepEqual(run.ref, captured.ref);
      if (phase === 'approve' || phase === 'reject') {
        const state = await run.status();
        await saveRunObservation(save, phase + '-status', run, state);
        assert.equal(state.run_id, captured.runId);
        assert.equal(state.status, 'waiting_checkpoint');
        assert.equal(state.checkpoint!.id, captured.checkpointId);
        if (rejecting) assert.equal(state.checkpoint!.checkpoint_cid, captured.summary.checkpointCid);
        const review = await client.reviewCheckpoint(captured.summary);
        assert.equal(Buffer.from(review.bytes).toString('base64'), captured.reviewBase64);
        checkReview(JSON.parse(Buffer.from(review.bytes).toString('utf8')),
          captured.summary, run.ref, value.review);
        const resolveCheckpoint = rejecting ? reject : approve;
        assert.equal(typeof resolveCheckpoint, 'function', 'The selected resolution must be explicitly configured');
        const answer = await resolveCheckpoint!(client, captured);
        if (loss !== undefined) await save('approval-answer', {ref: run.ref,
          statuses: answer.results.map(item => item.status)});
        assert.deepEqual(answer.results.map(item => item.status), ['committed']);
        if (rejecting || requireSignedApproval) {
          assert.equal(answer.signed.length, 1);
          const [signed] = answer.signed;
          const resolution = JSON.parse(signed.resolutionWire);
          assert.equal(resolution.decision, decision);
          assert.equal(resolution.checkpoint_id, captured.checkpointId);
          assert.equal(resolution.checkpoint_cid, captured.summary.checkpointCid);
          assert.equal(resolution.run_id, captured.runId);
          assert.equal(resolution.run_definition_cid, captured.ref.runDefinitionCid);
          if (requireSignedApproval) assert(text(signed.approvalEvidenceWire));
        }
        const terminal = await run.wait();
        await saveRunObservation(save, phase + '-wait', run, terminal);
        assert.equal(terminal.run_id, captured.runId);
        assert.equal(terminal.status, rejecting ? 'cancelled' : loss?.approveStatus ?? 'succeeded');
        if (rejecting) {
          await save('rejected', {binding: originalBinding,
            ref: run.ref, runId: captured.runId, status: terminal.status});
          await readOriginal(client, value.read, 'after-reject', value.read.beforeRows, save);
        }
        if (loss !== undefined) await save('reply-loss', {binding: originalBinding,
          ref: run.ref, runId: captured.runId, status: terminal.status});
        if (terminal.status === 'succeeded') {
          const rows = await run.result(value.effect.resultName).all();
          assert.deepEqual(rows, value.effect.expectedRows);
          const additionalResults = await readAdditionalResults(run, value.effect);
          await save('approved', {binding: originalBinding, ref: run.ref, rows,
            ...(value.effect.additionalResults === undefined ? {} : {additionalResults})});
          // The loss case observes the original operation only. Its parent
          // independently checks the provider target and complete control row.
          if (loss === undefined) {
            await readOriginal(client, value.read, 'after', value.read.afterRows, save);
          }
        }
      } else if (rejecting) {
        const rejected = await load('rejected');
        assert.deepEqual(rejected, {binding: originalBinding, ref: run.ref,
          runId: captured.runId, status: 'cancelled'});
        const state = await run.status();
        await saveRunObservation(save, 'reject-lookup', run, state);
        assert.equal(state.run_id, captured.runId);
        assert.equal(state.status, 'cancelled');
      } else if (loss !== undefined) {
        const observed = (await load('reply-loss')) as {binding: unknown; ref: unknown; runId: unknown; status: unknown};
        assert.deepEqual(observed.binding, originalBinding);
        assert.deepEqual(observed.ref, run.ref);
        assert.equal(observed.runId, captured.runId);
        assert.equal(observed.status, loss.approveStatus);
        // A fresh Client attaches and looks up only the SAME original Run.
        // No startSource, approval, resume, manual reconciliation or resend.
        const state = await run.status();
        await saveRunObservation(save, 'reply-loss-lookup', run, state);
        assert.equal(state.run_id, captured.runId);
        assert.equal(state.status, loss.lookupStatus);
        if (state.status === 'succeeded') {
          const rows = await run.result(value.effect.resultName).all();
          assert.deepEqual(rows, value.effect.expectedRows);
          const additionalResults = await readAdditionalResults(run, value.effect);
          await save('recovered', {binding: originalBinding, ref: run.ref, rows,
            ...(value.effect.additionalResults === undefined ? {} : {additionalResults})});
        }
      } else {
        const approved = (await load('approved')) as {binding: unknown; ref: unknown; rows: unknown; additionalResults?: unknown};
        assert.deepEqual(approved.binding, originalBinding);
        assert.deepEqual(approved.ref, run.ref);
        // The first read of the same original Run is Result, before status.
        // No startSource, approval, request recovery or provider resend occurs.
        const rows = await run.result(value.effect.resultName).all();
        assert.deepEqual(rows, value.effect.expectedRows);
        assert.deepEqual(rows, approved.rows);
        const additionalResults = await readAdditionalResults(run, value.effect);
        if (value.effect.additionalResults !== undefined) assert.deepEqual(additionalResults, approved.additionalResults);
        const state = await run.status();
        assert.equal(state.status, 'succeeded');
        assert.equal(state.run_id, captured.runId);
        await save('recovered', {binding: originalBinding, ref: run.ref, rows,
          ...(value.effect.additionalResults === undefined ? {} : {additionalResults})});
      }
    }
  } catch (error) {failed = true;primary = error;}
  const diagnosticFailures: unknown[] = [];
  const failureData = (cause: {name?: unknown; code?: unknown} | undefined) => {
    try {
      const token = (value: unknown): value is string => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,127}$/u.test(value);
      return {name: token(cause?.name) ? cause.name : undefined, code: token(cause?.code) ? cause.code : undefined};
    } catch {return {available: false};}
  };
  const recordClose = async (stage: 'started' | 'returned' | 'threw', cleanup?: unknown) => {
    if (observeClose === undefined) return;
    try {await observeClose({phase, pid: process.pid, stage, primaryPresent: failed,
      ...(failed ? {primary: failureData(primary as Parameters<typeof failureData>[0])} : {}),
      firstClose: {attempted: true, returned: stage === 'returned', state: stage === 'started' ? 'pending' : stage},
      ...(stage === 'threw' ? {cleanup: failureData(cleanup as Parameters<typeof failureData>[0])} : {})});}
    catch (cause) {diagnosticFailures.push(cause);}
  };
  await recordClose('started');
  let cleanupFailure, closeFailed = false;
  try {await client.close();}
  catch (cleanup) {cleanupFailure = cleanup;closeFailed = true;}
  await recordClose(closeFailed ? 'threw' : 'returned', cleanupFailure);
  if (closeFailed) {
    const cleanup = cleanupFailure;
    if (failed) throw new AggregateError([primary, cleanup], 'Workflow and client close both failed', {cause: primary});
    throw cleanup;
  }
  if (failed) throw primary;
  if (diagnosticFailures.length) throw new AggregateError(diagnosticFailures, 'RecordApprovalDiagnosticsFailed');
}
