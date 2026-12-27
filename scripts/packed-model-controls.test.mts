import assert from 'node:assert/strict';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {mkdtemp, mkdir, readFile, writeFile, lstat, readlink, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {modelRegistrationProjectFiles} from './fixtures/model-registration-project.mjs';
import {assertModelRequestSnapshotRefusal} from './fixtures/model-control-observations.mjs';
import {packedModelControlPhases, runPackedModelControls, assertPackedModelOutcome} from './packed-model-controls.mjs';

type ModelPhase = typeof packedModelControlPhases[number];
type RunControl = Parameters<typeof runPackedModelControls>;
type ModelControlArguments = RunControl[0];
type VerifyArguments = Parameters<NonNullable<NonNullable<RunControl[1]>['verifyPackages']>>;
type RefusalInput = Parameters<typeof assertModelRequestSnapshotRefusal>;
type OutcomeRows = Parameters<typeof assertPackedModelOutcome>[0];
type ObservedClose = {returned: boolean};

const repository = new URL('../', import.meta.url).pathname;
const work = (phase: ModelPhase) => ({complete: true, sourceAcquisitionStarts: phase === 'capture' ? 2 : 0,
  modelCallStarts: phase === 'capture' ? 4 : 0, effectReplacementReturns: phase === 'approve' ? 2 : 0});
function explicitRows(phase: ModelPhase, pid: number) {
  const firstClose = {attempted: true, returned: true};
  if (phase === 'budget') return [{kind: 'model-registry-budget', phase, pid, registeredMetadata: 129,
    selectedModelTasks: 0, status: 'passed', firstClose, submits: 2,
    requestMemory: {retainedBytes: 268435456, executionBytes: 268435456},
    budgetInputBytes: 8 * 1024 * 1024 + Buffer.byteLength('/**/ SELECT 7 AS n'),
    budgetRefusal: {verified: true, lookup: 'unresolvable', scope: 'request_snapshot', classification: 'resource_limit'},
    sameHostSmallResult: true, smallTerminal: {status: 'succeeded'}, workObservation: work(phase),
    aliveScopedFD: {after: 0}}];
  return [{phase, status: 'passed', firstFailedStep: null, firstClose, workObservation: work(phase)},
    {kind: 'model-registry-workflow', phase, pid, registeredMetadata: 129, selectedModelTasks: 2,
      selectedCallsOnCapture: 4, claims129SelectedSlots: false, originalImportFailed: false,
      inputsAbsentBeforeRecovery: phase !== 'capture', aliveScopedFD: {after: 0}}];
}
async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-packed-model-controls-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const consumer = join(root, 'software'); await mkdir(join(consumer, 'node_modules'), {recursive: true});
  const records: ModelControlArguments['records'] = packedModelControlPhases.map(phase => ({phase, completed: false, status: 'unexecuted'}));
  const failures: unknown[] = [], calls: ModelPhase[] = [];
  const verifies: VerifyArguments[] = [];
  let captureAdopted = false;
  const prepared = {consumer, manifest: {} as ModelControlArguments['prepared']['manifest'], manifestPath: join(root, 'manifest.json')};
  const command: ModelControlArguments['command'] = async (_exe, args, options) => {
    const phase = (args.length === 1 ? 'budget' : args[1]) as ModelPhase;
    if (phase === 'capture') assert(captureAdopted);
    calls.push(phase);
    assert.equal(options.timeout, 120000);
    assert.equal(await readlink(join(options.cwd, 'node_modules')), join(consumer, 'node_modules'));
    const registry = JSON.parse(await readFile(join(options.cwd, 'model-tasks.json'), 'utf8'));
    assert.equal(Object.keys(registry.tasks).length, 129);
    assert.equal(await readFile(join(options.cwd, 'workflow-original.mjs'), 'utf8'),
      await readFile(join(repository, 'adapters/host-node/fixtures/mock-project-effect-public.mjs'), 'utf8'));
    assert.equal(await readFile(join(options.cwd, 'mock-project-effect-protocol.fixture.mjs'), 'utf8'),
      await readFile(join(repository, 'adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs'), 'utf8'));
    if (phase !== 'budget') {
      assert.deepEqual(args.slice(2), [join(options.cwd, 'handoff.json'), 'deal-review-mock', 'two-models']);
      for (const path of ['deal-review.program.json', 'mock/deal-review.v1.answers.yaml', 'mock/deal-review-confirm.v1.answers.yaml']) {
        if (phase === 'capture') assert((await readFile(join(options.cwd, path))).length > 0);
        else await assert.rejects(lstat(join(options.cwd, path)), {code: 'ENOENT'});
      }
    }
    return {pid: 20000 + calls.length, code: 0, signal: null,
      stdout: explicitRows(phase, 20000 + calls.length).map(value => JSON.stringify(value)).join('\n') + '\n'};
  };
  return {root, prepared, records, failures, calls, verifies, command,
    async adoptCapture(project: string, runtime: string) {
      assert.equal(captureAdopted, false);
      assert.equal(project, join(root, 'model-registry-129'));
      assert.equal(runtime, join(consumer, 'node_modules/@actql/local-node/_build/local-runtime'));
      const config = JSON.parse(await readFile(join(project, 'actql.config.json'), 'utf8'));
      const policy = JSON.parse(await readFile(join(project, config.mock.upstream_model_outputs), 'utf8'));
      assert.equal(policy.inputs.length, 1);
      assert.equal(policy.inputs[0].producer_stage, 0);
      assert.equal(policy.inputs[0].producer_step, 3);
      assert.notEqual(policy.inputs[0].producer_task_cid, policy.receiving_task_cid);
      captureAdopted = true;
    },
    async adoptBudget(project: string, runtime: string, files: Readonly<Record<string, string>>) {
      assert.equal(project, join(root, 'model-registry-129-budget'));
      assert.equal(runtime, join(consumer, 'node_modules/@actql/local-node/_build/local-runtime'));
      assert.deepEqual(files, modelRegistrationProjectFiles('budget'));
      assert.equal(JSON.parse(files['actql.config.json']).mock.upstream_model_outputs, undefined);
    },
    verifyPackages: async (...args: VerifyArguments) => {verifies.push(args); assert.equal(args[2], consumer);}};
}

test('Model129 project registers metadata separately from two selected Tasks and four authored calls', () => {
  const files = modelRegistrationProjectFiles('capture'), registry = JSON.parse(files['model-tasks.json']) as {tasks: Record<string, string>};
  assert.equal(Object.keys(registry.tasks).length, 129);
  for (const [name, path] of Object.entries(registry.tasks)) {
    assert(files[path.replace(/^\.\//u, '')].startsWith(`task: ${name}\n`));
  }
  const selected = (JSON.parse(files['deal-review.program.json']) as {
    stages: {steps: {infer?: {contract: string}}[]}[];
  }).stages.flatMap(stage => stage.steps)
    .flatMap(step => step.infer ? [step.infer.contract] : []);
  assert.deepEqual(selected, ['model-task:deal-review.v1', 'model-task:deal-review-confirm.v1']);
  assert.equal(Object.keys(JSON.parse(files['actql.config.json']).mock.answers).length, 2);
});

test('Model controls reject inflated registration-as-call counts, replay and missing first close', () => {
  for (const phase of packedModelControlPhases) assertPackedModelOutcome(explicitRows(phase, 42) as OutcomeRows, phase, 42);
  for (const mutate of [rows => {rows[0].workObservation!.modelCallStarts = 129;},
    rows => {(rows[1] as {claims129SelectedSlots: boolean}).claims129SelectedSlots = true;}, rows => {rows[0].firstClose!.returned = false;}] satisfies ((rows: ReturnType<typeof explicitRows>) => void)[]) {
    const rows = explicitRows('capture', 42); mutate(rows);
    assert.throws(() => assertPackedModelOutcome(rows as OutcomeRows, 'capture', 42), {code: 'ERR_ASSERTION'});
  }
  const replay = explicitRows('recover', 42); replay[0].workObservation!.modelCallStarts = 1;
  assert.throws(() => assertPackedModelOutcome(replay as OutcomeRows, 'recover', 42), {code: 'ERR_ASSERTION'});
});

test('Model budget control requires exact original numerical refusal, not a label or returned Run', () => {
  const detail = {phase: 'request_snapshot', dimension: 'retention', requiredRetentionBytes: '20',
    requiredExecutionBytes: '30', availableRetentionBytes: '10', availableExecutionBytes: '10'};
  const memory = {retainedBytes: 10, executionBytes: 10};
  const document = 'SELECT 7 AS n';
  const input = {input: {text: document, format: 'sql'}, submissionRef: {nonce: 'original'}};
  const receipt = {input, lookup: 'unresolvable'};
  assert.equal(assertModelRequestSnapshotRefusal([detail], receipt, memory, document).verified, true);
  for (const [observations, observed] of ([
    [[], receipt], [[detail, detail], receipt], [[detail], {}],
    [[detail], {...receipt, outcome: {kind: 'accepted'}}],
    [[detail], {...receipt, attempt: {}}], [[detail], {...receipt, lookup: 'ready'}],
    [[detail], {input}], [[detail], {...receipt, input: {input: input.input}}],
    [[detail], {...receipt, input: {...input, input: {text: 'other', format: 'sql'}}}],
    [[{...detail, requiredRetentionBytes: '1'}], receipt], [[{...detail, phase: 'model_registry'}], receipt],
  ] satisfies [RefusalInput[0], RefusalInput[1]][])) {
    assert.throws(() => assertModelRequestSnapshotRefusal(observations, observed, memory, document),
      {code: 'ERR_ASSERTION'});
  }
});

test('Model control routing uses one verified artifact and removes Program/answers before approval and Saved', async t => {
  const f = await fixture(t);
  await runPackedModelControls({...f, repository}, {verifyPackages: f.verifyPackages});
  assert.deepEqual(f.calls, packedModelControlPhases); assert.equal(f.verifies.length, 2);
  assert.deepEqual(f.failures, []); assert(f.records.every(record => record.completed && record.status === 'passed'));
  assert.equal(f.records[0].inputRemoval!.completed, true); assert.equal(f.records[0].inputRemoval!.paths.length, 3);
  assert.equal(f.records[1].inputsAbsentBeforeRecovery, true);
  assert.equal(f.records[2].inputsAbsentAfterSaved, true);
  for (const name of ['model-registry-129', 'model-registry-129-budget']) {
    await assert.rejects(lstat(join(f.root, name, 'node_modules')), {code: 'ENOENT'});
  }
});

test('a refused Model adoption keeps the original inputs and only runs the independent budget', async t => {
  const f = await fixture(t), refusal = new Error('AdoptionRefused');
  await runPackedModelControls({...f, repository, async adoptCapture() {throw refusal;}},
    {verifyPackages: f.verifyPackages});
  assert.deepEqual(f.failures, [refusal]);
  assert.deepEqual(f.calls, ['budget']);
  assert.deepEqual(f.records.map(row => row.status), ['failed', 'unexecuted', 'unexecuted', 'passed']);
  const original = modelRegistrationProjectFiles('capture');
  for (const name of ['actql.config.json', 'mock/upstream-model-outputs.json', 'deal-review.program.json']) {
    assert.equal(await readFile(join(f.root, 'model-registry-129', name), 'utf8'), original[name]);
  }
});

test('Model capture timeout preserves same-child primary and pending close and leaves recovery unexecuted', async t => {
  const f = await fixture(t), original = Object.assign(new Error('OriginalTimeout'), {code: 'ETIMEDOUT'}) as Error & {
    code: string; commandResult?: Awaited<ReturnType<ModelControlArguments['command']>>;
  };
  await runPackedModelControls({...f, repository, async command(exe, args, options) {
    if (args[1] !== 'capture') return f.command(exe, args, options);
    const pending = {phase: 'capture', pid: 81, status: 'failed', code: 'OriginalBeforeClose',
      firstClose: {attempted: true, returned: false, state: 'pending'}};
    await writeFile(join(options.cwd, 'capture.pending.json'), JSON.stringify(pending));
    original.commandResult = {pid: 81, code: null, signal: 'SIGTERM', stdout: ''}; throw original;
  }}, {verifyPackages: f.verifyPackages});
  assert.strictEqual(f.failures[0], original);
  assert.equal((f.records[0].partialObservation as {code: string}).code, 'OriginalBeforeClose');
  assert.equal((f.records[0].partialObservation as {firstClose: ObservedClose}).firstClose.returned, false);
  assert.equal(f.records[0].completed, false); assert.equal(f.records[0].status, 'failed');
  assert(f.records.slice(1, 3).every(record => !record.completed && record.status === 'unexecuted'));
  assert.equal(f.records[3].status, 'passed');
  assert((await readFile(join(f.root, 'model-registry-129/deal-review.program.json'))).length > 0);
});

test('Model capture cannot remove inputs merely because a child exited zero', async t => {
  const f = await fixture(t);
  await runPackedModelControls({...f, repository, async command(exe, args, options) {
    const result = await f.command(exe, args, options);
    if (args[1] === 'capture') {
      const rows = result.stdout.trim().split('\n').map(row => JSON.parse(row) as {firstClose: ObservedClose}); rows[0].firstClose.returned = false;
      result.stdout = rows.map(row => JSON.stringify(row)).join('\n');
    }
    return result;
  }}, {verifyPackages: f.verifyPackages});
  assert.equal(f.records[0].status, 'failed'); assert.equal((f.records[0].summary!.firstClose as ObservedClose).returned, false);
  assert.equal(f.records[0].inputRemoval, undefined);
  assert((await readFile(join(f.root, 'model-registry-129/mock/deal-review.v1.answers.yaml'))).length > 0);
});

test('Model input-removal refuses changed authored input after a real close receipt', async t => {
  const f = await fixture(t);
  await runPackedModelControls({...f, repository, async command(exe, args, options) {
    const result = await f.command(exe, args, options);
    if (args[1] === 'capture') await writeFile(join(options.cwd, 'deal-review.program.json'), 'changed');
    return result;
  }}, {verifyPackages: f.verifyPackages});
  assert.equal(f.records[0].status, 'failed'); assert.equal(f.records[0].inputRemoval!.completed, false);
  assert.deepEqual(f.records[0].inputRemoval!.paths, []);
  assert.equal(await readFile(join(f.root, 'model-registry-129/deal-review.program.json'), 'utf8'), 'changed');
});
