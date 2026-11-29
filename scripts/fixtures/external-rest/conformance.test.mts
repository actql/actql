import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import type {OpenMode} from 'node:fs';
import type {Execution, RunReference} from '@actql/sdk';
import fs, {mkdtemp, mkdir, readFile, rm, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {realpathSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {captureStandardRestRead, observeOwnScopedStateFds, scopedStateFdCommand} from './conformance.mjs';
import {cancelStandardRestAtPageBarrier} from './cancel-conformance.mjs';
import {assertTimedValuesExplanation} from './timed-inputs.fixture.mjs';

type CaptureArguments = Parameters<typeof captureStandardRestRead>;
type CancelArguments = Parameters<typeof cancelStandardRestAtPageBarrier>;
type ValuesExplanation = Parameters<typeof assertTimedValuesExplanation>[0];
type Receipt = {
  acknowledged: boolean; passed: boolean; publicCloseAcknowledged: boolean; scopedStateFd0: boolean;
  fd: {scopedStateFd0: boolean; aliveAfterClose: boolean};
  primary: {code: string; message: string};
};

// These deliberately partial objects model only the caller protocol. Keep
// their casts at the test boundary; production requires the original SDK.
function captureFixtureRead(client: unknown, options: Omit<CaptureArguments[1], 'publicSdk'> & {publicSdk: unknown}) {
  return captureStandardRestRead(client as CaptureArguments[0], options as CaptureArguments[1]);
}
function cancelFixtureAtPageBarrier(client: unknown, options: Omit<CancelArguments[1], 'publicSdk'> & {publicSdk: unknown}) {
  return cancelStandardRestAtPageBarrier(client as CancelArguments[0], options as CancelArguments[1]);
}
function assertFixtureValuesExplanation(view: unknown, ref: RunReference, saved?: unknown) {
  return assertTimedValuesExplanation(view as ValuesExplanation, ref, saved as ValuesExplanation | undefined);
}

test('scoped FD observations select the existing Linux and Darwin lsof locations', () => {
  assert.equal(scopedStateFdCommand('linux'), '/usr/bin/lsof');
  assert.equal(scopedStateFdCommand('darwin'), '/usr/sbin/lsof');
});

test('scoped FD command failure or nonempty output cannot become an empty observation', t => {
  // Explicit command results cover only this observer's refusal logic, not a
  // physical descriptor observation or product cleanup acknowledgement.
  type Probe = {status: number | null; stdout: string; stderr: string; error?: Error};
  let result: Probe;
  const calls: {command: string; args: readonly string[]; options: unknown}[] = [];
  const spawnProbe = (command: string, args: readonly string[], options: unknown) => {
    calls.push({command, args, options}); return result;
  };
  t.mock.method(childProcess, 'spawnSync', spawnProbe as typeof childProcess.spawnSync);
  syncBuiltinESMExports();
  try {
    for (const [value, empty] of [
      [{status: 1, stdout: '', stderr: ''}, true],
      [{status: null, stdout: '', stderr: '',
        error: Object.assign(new Error('authored unavailable command'), {code: 'ENOENT'})}, false],
      [{status: 2, stdout: '', stderr: 'authored failure'}, false],
      [{status: 0, stdout: 'p1\nf3\nn/authored-root/file\n', stderr: ''}, false],
      [{status: 1, stdout: '', stderr: 'authored warning'}, false],
    ] satisfies [Probe, boolean][]) {
      result = value;
      const observed = observeOwnScopedStateFds(['/authored-root']);
      assert.equal(observed.scopedStateFd0, empty);
      assert.equal(observed.observations[0].command, scopedStateFdCommand(process.platform));
    }
    assert.equal(calls.length, 5);
    for (const call of calls) {
      assert.equal(call.command, scopedStateFdCommand(process.platform));
      assert.deepEqual(call.args, ['-nP', '-a', '-p', String(process.pid), '+D', '/authored-root', '-F', 'pfn']);
    }
  } finally {
    t.mock.restoreAll(); syncBuiltinESMExports();
  }
});

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(realpathSync(tmpdir()), 'actql-rest-caller-mechanism-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const state = join(root, 'state'); await mkdir(state);
  const outputRoot = join(root, 'report');
  return {root, state, outputRoot, read: async (name: string): Promise<Receipt> => JSON.parse(await readFile(join(outputRoot, name), 'utf8'))};
}

test('conformance caller captures the actual original pending projection before wait and closes once', async t => {
  const f = await fixture(t), events: string[] = [];
  const reference = {run: 'synthetic-mechanism-only'}, rows = [{id: 'authored'}];
  const execution = {ref: reference, wait: async () => {events.push('wait');return {status: 'succeeded'};},
    status: async () => ({status: 'succeeded'}), result: (name: string) => {
      assert.equal(name, 'rows'); return {all: async () => structuredClone(rows)};
    }};
  const pending = Promise.resolve(execution);
  const publicSdk = {getSubmissionInput(value: unknown) {assert.equal(value, pending);
    events.push('original-getter'); return {original: 'synthetic-input'};}};
  const client = {startSource() {events.push('start'); return pending;},
    close: async () => events.push('first-close')};
  const result = await captureFixtureRead(client, {publicSdk, program: {version: 'synthetic'},
    assertRows: actual => assert.deepEqual(actual, rows), outputRoot: f.outputRoot, stateRoots: [f.state]});
  assert.deepEqual(events, ['start', 'original-getter', 'wait', 'first-close']);
  assert.deepEqual(result, {reference, rows});
  assert.deepEqual(await f.read('original-submission-input.json'),
    {available: true, input: {original: 'synthetic-input'}});
  assert.deepEqual(await f.read('original-wait.json'), {status: 'succeeded'});
  const close = await f.read('first-close.json');
  assert.equal(close.acknowledged, true); assert.equal(close.fd.scopedStateFd0, true);
  assert.equal(close.fd.aliveAfterClose, true);
});

test('author conformance submits the original Program and bindings once', async t => {
  const f = await fixture(t), events: string[] = [];
  const program = {version: 'synthetic'};
  const parameters = {depth: 9};
  const pending = Promise.resolve({
    ref: {run: 'synthetic-author-check'}, wait: async () => ({status: 'succeeded'}),
    status: async () => ({status: 'succeeded'}), result: () => ({all: async () => [{depth: 9}]}),
  });
  const client = {
    start(original: unknown, options: unknown) {
      assert.equal(original, program);
      assert.deepEqual(options, {parameters});
      events.push('start');
      return pending;
    },
    async close() {events.push('close');},
  };
  await captureFixtureRead(client, {publicSdk: {getSubmissionInput: () => ({})}, program,
    parameters, programInput: true, assertRows: rows => assert.deepEqual(rows, [{depth: 9}]),
    outputRoot: f.outputRoot, stateRoots: [f.state]});
  assert.deepEqual(events, ['start', 'close']);
});

test('a pre-ref public rejection keeps original input and failure without an invented refusal', async t => {
  const f = await fixture(t), primary = Object.assign(new Error('original synthetic unknown'), {code: 'SubmissionUnknown'});
  const pending = Promise.reject(primary); let starts = 0, closes = 0;
  const client = {startSource() {starts++; return pending;}, close: async () => {closes++;}};
  const publicSdk = {getSubmissionInput(value: unknown) {assert.equal(value, pending); return {original: 'before-ref'};}};
  await assert.rejects(captureFixtureRead(client, {publicSdk, program: {},
    assertRows: () => assert.fail('No rows available'), outputRoot: f.outputRoot, stateRoots: [f.state]}),
  (cause: unknown) => cause === primary);
  assert.equal(starts, 1); assert.equal(closes, 1);
  assert.deepEqual(await f.read('original-submission-input.json'), {available: true, input: {original: 'before-ref'}});
  const report = await f.read('outcome.json');
  assert.equal(report.passed, false); assert.equal(report.primary.code, 'SubmissionUnknown');
  assert.equal(report.publicCloseAcknowledged, true);
  assert.equal(Object.hasOwn(report, 'knownNotAccepted'), false);
});

test('empty scoped descriptors never turn a failed first close into ACK or success', async t => {
  const f = await fixture(t), cleanup = Object.assign(new Error('synthetic cleanup pending'), {code: 'ClientCleanupPending'});
  const execution = {ref: {run: 'synthetic-close-only'}, wait: async () => ({status: 'succeeded'}),
    status: async () => ({status: 'succeeded'}), result: () => ({all: async () => []})};
  let closes = 0;
  const client = {startSource: () => Promise.resolve(execution),
    close: async () => {closes++; throw cleanup;}};
  await assert.rejects(captureFixtureRead(client, {
    publicSdk: {getSubmissionInput: () => ({original: 'close-case'})}, program: {},
    assertRows: rows => assert.deepEqual(rows, []), outputRoot: f.outputRoot, stateRoots: [f.state]}),
  (cause: unknown) => cause === cleanup);
  assert.equal(closes, 1);
  const close = await f.read('first-close.json'), report = await f.read('outcome.json');
  assert.equal(close.fd.scopedStateFd0, true); assert.equal(close.acknowledged, false);
  assert.equal(report.passed, false); assert.equal(report.publicCloseAcknowledged, false);
});


test('a missing canonical SDK getter still closes the opened client without submitting', async t => {
  const f = await fixture(t); let starts = 0, closes = 0;
  const client = {startSource() {starts++; throw new Error('Must not submit');},
    close: async () => {closes++;}};
  await assert.rejects(captureFixtureRead(client, {publicSdk: {}, program: {},
    assertRows() {}, outputRoot: f.outputRoot, stateRoots: [f.state]}), {code: 'ERR_ASSERTION'});
  assert.equal(starts, 0); assert.equal(closes, 1);
  const report = await f.read('outcome.json');
  assert.equal(report.passed, false); assert.equal(report.publicCloseAcknowledged, true);
});

test('a throwing canonical submission getter keeps the same pending rejection observed and closes once', async t => {
  const f = await fixture(t);
  const submissionFailure = Object.assign(new Error('synthetic original pending rejection'), {code: 'SubmissionUnknown'});
  const projectionFailure = new Error('synthetic original getter failure');
  let starts = 0, closes = 0;
  const pending = Promise.reject(submissionFailure);
  const client = {startSource() {starts++; return pending;}, close: async () => {closes++;}};
  const publicSdk = {getSubmissionInput(value: unknown) {assert.equal(value, pending);throw projectionFailure;}};
  await assert.rejects(captureFixtureRead(client, {publicSdk, program: {},
    assertRows() {assert.fail('No rows are available');},
    outputRoot: f.outputRoot, stateRoots: [f.state]}), (cause: unknown) => cause === projectionFailure);
  assert.equal(starts, 1);assert.equal(closes, 1);
  const report = await f.read('outcome.json');
  assert.equal(report.passed, false);assert.equal(report.primary.message, projectionFailure.message);
  assert.equal(report.publicCloseAcknowledged, true);
  assert.equal(Object.hasOwn(report, 'knownNotAccepted'), false);
});

test('an original failed wait cannot be replaced by later successful status or rows', async t => {
  const f = await fixture(t), events: string[] = [];
  const reference = {run: 'synthetic-original-failed-wait'};
  const waited = {status: 'failed', result_available: false};
  const pending = Promise.resolve({ref: reference,
    wait: async () => {events.push('wait');return waited;},
    status: async () => {events.push('status');return {status: 'succeeded'};},
    result: () => ({all: async () => {events.push('rows');return [];}})});
  const client = {startSource: () => {events.push('start');return pending;},
    close: async () => {events.push('first-close');}};
  await assert.rejects(captureFixtureRead(client, {
    publicSdk: {getSubmissionInput(value: unknown) {assert.equal(value, pending);return {original: 'failed-wait'};}},
    program: {}, assertRows: rows => assert.deepEqual(rows, []),
    outputRoot: f.outputRoot, stateRoots: [f.state]}), {code: 'ERR_ASSERTION'});
  assert.deepEqual(events, ['start', 'wait', 'first-close']);
  assert.deepEqual(await f.read('original-reference.json'), reference);
  assert.deepEqual(await f.read('original-wait.json'), waited);
  const outcome = await f.read('outcome.json');
  assert.equal(outcome.passed, false);assert.equal(outcome.publicCloseAcknowledged, true);
  assert.equal(outcome.scopedStateFd0, true);
});


// Explicit synthetic public ports exercise only the existing fixture caller.
// They supply no product Run, authority, provider or physical-stop evidence.
function cancellationPorts(events: string[]) {
  const reference = {run: 'synthetic-marker-only'};
  const execution = {ref: reference,
    status: async () => ({status: 'running', result_available: false,
      control: {physical_stop: 'unknown', revision: 2}}),
    cancel: async (options: NonNullable<Parameters<Execution['cancel']>[0]>) => {
      events.push('cancel');
      return {kind: 'accepted', cancellation: {kind: 'accepted', ref: reference,
        cancelRef: {...reference, cancelId: options.cancelId, expectedRevision: options.expectedRevision}}};
    },
    wait: async () => {events.push('wait');return {status: 'cancelled', result_available: false,
      control: {cancellation_requested: true, physical_stop: 'confirmed'}};},
  };
  const pending = Promise.resolve(execution);
  return {client: {startSource() {events.push('start');return pending;},
    close: async () => {events.push('close');}},
  publicSdk: {getSubmissionInput(value: unknown) {assert.equal(value, pending);return {original: 'synthetic'};},
    explainCancellation: (answer: {kind: string}) => ({kind: answer.kind})}};
}

test('REST cancel marker stays absent until the original write has complete bytes', async t => {
  const f = await fixture(t), events: string[] = [];
  await mkdir(f.outputRoot);
  const pageEnteredPath = join(f.root, 'page-entered.json');
  await writeFile(pageEnteredPath, JSON.stringify({page: 2, replyHeld: true}));
  const marker = join(f.root, 'cancel-returned.json'), partial = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>(), originalWrite = fs.writeFile, originalOpen = fs.open;
  const writeProbe = async (path: string, data: string, options: {flag: OpenMode; mode: number}) => {
    if (path !== marker && path !== marker + '.pending') return originalWrite(path, data, options);
    const handle = await originalOpen(path, options.flag, options.mode);
    try {
      const bytes = Buffer.from(data);
      await handle.writeFile(bytes.subarray(0, 1));
      partial.resolve();
      await release.promise;
      await handle.writeFile(bytes.subarray(1));
    } finally {await handle.close();}
  };
  t.mock.method(fs, 'writeFile', writeProbe as typeof fs.writeFile);
  syncBuiltinESMExports();
  const ports = cancellationPorts(events);
  const flight = cancelFixtureAtPageBarrier(ports.client, {publicSdk: ports.publicSdk,
    program: {}, outputRoot: f.outputRoot, stateRoots: [f.state],
    pageEnteredPath, cancellationReturnedPath: marker});
  const observed = flight.then(value => ({value}), (error: unknown) => ({error}));
  try {
    const entered = await Promise.race([partial.promise.then(() => true), observed]);
    assert.equal(entered, true, 'Existing caller did not reach original marker write');
    await assert.rejects(readFile(marker, 'utf8'), {code: 'ENOENT'});
    release.resolve();
    const terminal = await observed;
    assert.equal('error' in terminal ? terminal.error : undefined, undefined);
    const value = JSON.parse(await readFile(marker, 'utf8'));
    assert.equal(value.returned, true);assert.equal(value.answer.kind, 'accepted');
    await assert.rejects(readFile(marker + '.pending'), {code: 'ENOENT'});
    assert.deepEqual(events, ['start', 'cancel', 'wait', 'close']);
  } finally {
    release.resolve();await observed;
    t.mock.restoreAll();syncBuiltinESMExports();
  }
});

test('REST cancel marker refuses replacement and keeps the original complete marker', async t => {
  const f = await fixture(t), marker = join(f.root, 'cancel-returned.json');
  const pageEnteredPath = join(f.root, 'page-entered.json');
  await writeFile(pageEnteredPath, JSON.stringify({page: 2, replyHeld: true}));
  let originalMarker: Buffer;
  for (const index of [0, 1]) {
    const events: string[] = [], ports = cancellationPorts(events), outputRoot = join(f.root, 'attempt-' + index);
    await mkdir(outputRoot);
    const flight = cancelFixtureAtPageBarrier(ports.client, {publicSdk: ports.publicSdk,
      program: {}, outputRoot, stateRoots: [f.state], pageEnteredPath, cancellationReturnedPath: marker});
    if (index === 0) await flight;
    else await assert.rejects(flight, {code: 'EEXIST'});
    assert.equal(events.filter(value => value === 'cancel').length, 1);
    assert.equal(events.filter(value => value === 'close').length, 1);
    if (index === 0) originalMarker = await readFile(marker);
    else assert.deepEqual(await readFile(marker), originalMarker!);
  }
});

test('REST cancel keeps malformed published page markers as failure without parsing retries', async t => {
  const f = await fixture(t), events: string[] = [], ports = cancellationPorts(events);
  await mkdir(f.outputRoot);
  const pageEnteredPath = join(f.root, 'page-entered.json');
  await writeFile(pageEnteredPath, '{');
  await assert.rejects(cancelFixtureAtPageBarrier(ports.client, {publicSdk: ports.publicSdk,
    program: {}, outputRoot: f.outputRoot, stateRoots: [f.state], pageEnteredPath,
    cancellationReturnedPath: join(f.root, 'must-not-exist.json')}), SyntaxError);
  assert.deepEqual(events, ['start', 'close']);
  await assert.rejects(readFile(join(f.root, 'must-not-exist.json')), {code: 'ENOENT'});
});

// These are caller-oracle DATA controls, not a compiler issuance or a closed
// envelope admission. The real normal caller receives the SDK-validated view.
type AuthoredValues = {
  version: string; run_ref: {-readonly [Key in keyof RunReference]: RunReference[Key]};
  explanation: {state: string; reason?: string; facts?: {disclosure: string; compiled_plan_cid: string;
    steps: {step_id: string; key: {self_cid: string; compiled_plan_cid: string}; operator: string;
      meaning: {kind: string; row_count?: number; schema: {fields: {name: string; presence: string;
        type: {projection: string; kind: string; nullable: boolean; value?: string}}[]}}}[]}};
};

function authoredValuesExplanation(): AuthoredValues {
  const ref = {namespaceId: 'synthetic-oracle', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
    runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
  const plan = 'sha256:' + 'c'.repeat(64), step = 'sha256:' + 'd'.repeat(64);
  return {version: 'actql-run-explanation-view/0.1', run_ref: ref,
    explanation: {state: 'projected', facts: {disclosure: 'structural', compiled_plan_cid: plan,
      steps: [{step_id: step, key: {self_cid: step, compiled_plan_cid: plan}, operator: 'values',
        meaning: {kind: 'values', schema: {fields: [
          {name: 'id', presence: 'required', type: {projection: 'shape_and_nullability', kind: 'number', nullable: false}},
          {name: 'label', presence: 'required', type: {projection: 'shape_and_nullability', kind: 'string', nullable: false}},
        ]}}}]}}};
}

test('timed Values Facts oracle requires its authored schema and complete same-Saved original', () => {
  const original = authoredValuesExplanation(), saved = structuredClone(original);
  assert.deepEqual(assertFixtureValuesExplanation(original, original.run_ref), {
    originalRefExact: true, authoredValuesSchemaExact: true, savedWholeOriginalExact: false});
  assert.equal(assertFixtureValuesExplanation(saved, original.run_ref, original).savedWholeOriginalExact, true);
  saved.explanation.facts!.disclosure = 'changed';
  assert.throws(() => assertFixtureValuesExplanation(saved, original.run_ref, original));
});

test('timed Values Facts oracle refuses absence, foreign originals and literal/cardinality leakage', () => {
  for (const mutate of [
    (view: AuthoredValues) => {view.explanation = {state: 'not_projected', reason: 'not_retained'};},
    (view: AuthoredValues) => {view.run_ref.namespaceId = 'foreign';},
    (view: AuthoredValues) => {view.explanation.facts!.steps[0].key.compiled_plan_cid = 'foreign';},
    (view: AuthoredValues) => {view.explanation.facts!.steps[0].meaning.schema.fields[0].name = 'changed';},
    (view: AuthoredValues) => {view.explanation.facts!.steps[0].meaning.row_count = 2;},
    (view: AuthoredValues) => {view.explanation.facts!.steps[0].meaning.schema.fields[1].type.value = '東京';},
  ]) {
    const original = authoredValuesExplanation(), changed = structuredClone(original);
    mutate(changed);
    assert.throws(() => assertFixtureValuesExplanation(changed, original.run_ref));
  }
});
