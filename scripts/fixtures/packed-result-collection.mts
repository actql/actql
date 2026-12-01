// Run only in an exact normal installed namespace. The second process reads
// the original Saved Result; it has no Program file and submits nothing.
import assert from 'node:assert/strict';
import {readFile, writeFile, unlink} from 'node:fs/promises';
import {join} from 'node:path';
import {setTimeout} from 'node:timers/promises';
import {open} from '@actql/node';
import {getSubmissionOutcome, getSubmissionInput, getSubmissionAttempt} from '@actql/sdk';
import type {Client, Execution, RunReference, RunState} from '@actql/sdk';
import {observeRecordApprovalDescriptors} from './record-approval/scoped-fds.fixture.mjs';

type RequestMemory = {retainedBytes: number; executionBytes: number};
type PhaseRecord = {name: string; startedAt: string; complete?: boolean};
type Step = <Result>(name: string, action: () => Promise<Result>) => Promise<Result>;
type Save = (name: string, value: unknown) => Promise<void>;
type FailureData = {name?: unknown; code?: unknown};
type NamedResult = ReturnType<Execution['result']>;
type ReadNextAction = Extract<RunState['next_action'], {kind: 'read_result'}>;
type SavedResult = {ref: RunReference; resultName: string};
type CollectionCase = Partial<SavedResult> & {
  id?: string; count?: number; rows?: number; wireBytes?: number; maxRowWireBytes?: number;
  inputUtf8Bytes?: number; expectedRefusal?: string; disposition?: string; complete: boolean;
};
type BudgetAmounts = {
  requested: string; remaining: string; policy: string; requestedIsLowerBound: boolean;
};
type WorkDiagnostic = {code: string; phase: string; task: number} & (
  {kind: 'control_work'; controlWorkLimit: number; budget?: undefined} |
  {kind: 'value_capture_work'; step: number; workLimit: number; budget: BudgetAmounts} |
  {kind: 'resource'; dimension: string; budget: BudgetAmounts}
);
type DispatchObservation = {ref: unknown; code: string; primaryCode: string; primaryDiagnostic?: WorkDiagnostic};
type CapacityObservation = {
  phase: string; dimension: string; requiredRetentionBytes: string; requiredExecutionBytes: string;
  availableRetentionBytes: string; availableExecutionBytes: string;
};
type Receipt = {
  outcome: ReturnType<typeof getSubmissionOutcome>;
  input: ReturnType<typeof getSubmissionInput>;
  attempt: ReturnType<typeof getSubmissionAttempt>;
};
type Handoff = SavedResult & {count: number; largeRow?: SavedResult & {
  rows: number; fields: number; textUnitsPerField: number; wireBytes: number;
}};
type Report = Record<string, unknown> & {
  phase: string; pid: number; cases: CollectionCase[]; submits: number; firstClose: string;
  firstCloseCalls: number; complete: boolean; phases: PhaseRecord[];
  diagnosticErrors?: FailureData[]; firstFailedStep?: string;
  sourceFreeMaxWork?: number; requestMemory?: RequestMemory;
  currentRunResult?: {kind: string; ref?: RunReference; resultName?: string; purpose?: string;
    count?: number; complete?: boolean; terminal?: unknown};
  budgetInput?: {utf8Bytes: number; utf16Units: number; arrayElements: number; original: string};
  largeRowTerminals?: {id: string; status: string; resultAvailable: boolean; physicalStop: unknown}[];
  workRefusal?: ReturnType<typeof originalControlWorkRefusal>;
  originalProgramsRemovedAfterFirstClose?: number;
};

const [phase, handoffPath] = process.argv.slice(2);
assert(['budget', 'memory-recovery', 'work-recovery', 'accepted-memory-recovery', 'capture', 'saved', 'large-row-capture', 'large-row-saved'].includes(phase));
assert.equal(typeof handoffPath, 'string');
const stateDir = join(process.cwd(), phase === 'budget' || phase.endsWith('-recovery') ? phase + '-state' : phase.startsWith('large-row-') ? 'large-row-state' : 'state');
const counts = [9999, 10000, 10001, 100000];
const report: Report = {phase, pid: process.pid, cases: [], submits: 0,
  firstClose: 'unobserved', firstCloseCalls: 0, complete: false, phases: []};
const save: Save = (name, value) => writeFile(name, JSON.stringify(value, null, 2) + '\n', {mode: 0o600});
const started = process.hrtime.bigint();
const progress = async (event: string, current?: PhaseRecord) => {
  try {
    await save(`${phase}.progress.json`, {phase, pid: report.pid, event,
      step: current?.name ?? null, elapsedNs: Number(process.hrtime.bigint() - started),
      complete: report.complete, firstClose: report.firstClose,
      submits: report.submits, sourceFreeMaxWork: report.sourceFreeMaxWork ?? null,
      requestMemory: report.requestMemory ?? null,
      currentRunResult: report.currentRunResult ?? null,
      phases: report.phases.slice(-64)});
  } catch (error) {
    const failures = report.diagnosticErrors ??= [];
    if (failures.length < 4) failures.push({name: (error as FailureData | null | undefined)?.name, code: (error as FailureData | null | undefined)?.code});
  }
};
const span: Step = async (name, action) => {
  const value: PhaseRecord = {name, startedAt: new Date().toISOString()}; report.phases.push(value);
  const started = process.hrtime.bigint(), cpu = process.cpuUsage();
  await progress('start', value);
  try {const result = await action(); value.complete = true; return result;}
  catch (error) {value.complete = false; report.firstFailedStep ??= name; throw error;}
  finally {
    const used = process.cpuUsage(cpu);
    Object.assign(value, {endedAt: new Date().toISOString(), wallNs: Number(process.hrtime.bigint() - started),
      cpuUserUs: used.user, cpuSystemUs: used.system,
      scope: 'Same collection child, inclusive operation interval; observation overhead included'});
    await progress('end', value);
  }
};
function collectionProgram(count: number) {
  // Small Program, 100k small rows: no enormous VALUES text.
  const digits = Array.from({length: 10}, (_, n) => `SELECT ${n} AS n`).join(' UNION ALL ');
  // These two output boundaries fit four decimal digits. Keep the original
  // larger statements unchanged rather than filtering 100k candidates twice.
  if (count === 9999 || count === 10000) {
    return `WITH d AS (${digits}) SELECT 0 AS n FROM d a CROSS JOIN d b CROSS JOIN d c CROSS JOIN d e WHERE a.n + 10*b.n + 100*c.n + 1000*e.n < ${count}`;
  }
  return `WITH d AS (${digits}) SELECT 0 AS n FROM d a CROSS JOIN d b CROSS JOIN d c CROSS JOIN d e CROSS JOIN d f WHERE a.n + 10*b.n + 100*c.n + 1000*e.n + 10000*f.n < ${count}`;
}
function oversizedRowProgram() {
  return `SELECT [${new Array(20000).fill('0').join(',')}] AS cells`;
}
function largeRowProgram() {
  // The authored input stays below64KiB; seventeen fields retain the SAME
  // checked64k text and produce an independently expected row above1MiB.
  return `WITH x AS (SELECT '${'x'.repeat(64000)}' AS t) SELECT ${
    Array.from({length: 17}, (_, n) => `t AS f${n}`).join(',')} FROM x`;
}
// Isolated 100M-work regression for the actual normal publication refusal.
// One original 64k literal is projected263 times, or joined into272 small rows.
function largeRow16Program(id: string) {
  const text = "WITH x AS (SELECT '" + 'x'.repeat(64000) + "' AS t)";
  if (id === 'one-row') return text + ' SELECT ' +
    Array.from({length: 263}, (_, n) => `t AS f${n}`).join(',') + ' FROM x';
  assert.equal(id, 'many-rows');
  const branch = (count: number) => Array.from({length: count}, (_, n) => `SELECT ${n} AS n`).join(' UNION ALL ');
  return text + `, a AS (${branch(17)}), b AS (${branch(16)}) SELECT a.n AS a, b.n AS b, t AS t FROM x CROSS JOIN a CROSS JOIN b`;
}
function exactLargeRow16Rows(rows: readonly Record<string, unknown>[], id: string) {
  const text = 'x'.repeat(64000), limit = 16777216;
  if (id === 'one-row') {
    assert.deepEqual(rows, [Object.fromEntries(Array.from({length: 263}, (_, n) => [`f${n}`, text]))]);
  } else {
    assert.equal(id, 'many-rows');
    const expected = Array.from({length: 17}, (_, a) =>
      Array.from({length: 16}, (_, b) => ({a, b, t: text}))).flat();
    assert.deepEqual([...rows].sort((left, right) => (left.a as number) - (right.a as number) || (left.b as number) - (right.b as number)), expected);
  }
  const sizes = rows.map(row => Buffer.byteLength(JSON.stringify(row), 'utf8'));
  const wireBytes = sizes.reduce((sum, bytes) => sum + bytes, 0);
  const maxRowWireBytes = Math.max(...sizes);
  assert(wireBytes > limit);
  if (id === 'one-row') {assert.equal(wireBytes, 16834521); assert(maxRowWireBytes > limit);}
  else {assert.equal(rows.length, 272); assert(maxRowWireBytes < limit);}
  return {rows: rows.length, wireBytes, maxRowWireBytes};
}
// A long comment has no data rows or execution work. Its original request
// snapshot alone outgrows this phase's fixed 256MiB while the later query fits.
function memoryRecoveryProgram() {
  return '/*' + 'x'.repeat(8 * 1024 * 1024) + '*/ SELECT 7 AS n';
}
function originalControlWorkRefusal(observations: readonly DispatchObservation[], ref: RunReference, terminal: RunState, selectedWorkLimit: number) {
  assert.equal(terminal.status, 'failed');
  assert.equal(terminal.result_available, false);
  assert.equal(observations.length, 1);
  const original = observations[0]!;
  assert.deepEqual(original.ref, ref);
  assert.equal(original.code, 'CapturedRunExecutionFailed');
  assert.equal(original.primaryCode, 'MoonBitHostFailure');
  const data = original.primaryDiagnostic;
  assert(data !== undefined && data !== null && typeof data === 'object',
    'OriginalControlWorkDiagnosticUnavailable');
  assert.equal(data.code, 'MoonBitHostFailure');
  assert.equal(data.phase, 'local_managed_advance');
  assert(Number.isSafeInteger(data.task) && data.task >= 0 && data.task <= 2147483647);
  if (data.kind === 'control_work') {
    assert.deepEqual(Object.keys(data).sort(), ['code', 'controlWorkLimit', 'kind', 'phase', 'task']);
    assert.equal(data.controlWorkLimit, selectedWorkLimit);
  } else {
    assert.equal(data.kind, 'value_capture_work');
    assert.deepEqual(Object.keys(data).sort(), ['budget', 'code', 'kind', 'phase', 'step', 'task', 'workLimit']);
    assert(Number.isSafeInteger(data.step) && data.step >= 0 && data.step <= 2147483647);
    assert.equal(data.workLimit, selectedWorkLimit);
  }
  const publicBudget = originalPublicBudget(terminal, data, selectedWorkLimit,
    'installation.sourceFreeMaxWork');
  return {...data, publicBudget, verified: true};
}
function originalAcceptedMemoryRefusal(observations: readonly DispatchObservation[], ref: RunReference, terminal: RunState, memory: RequestMemory) {
  assert.equal(terminal.status, 'failed');
  assert.equal(terminal.result_available, false);
  assert.equal(terminal.control?.physical_stop, 'confirmed');
  assert.equal(observations.length, 1);
  const original = observations[0]!;
  assert.deepEqual(original.ref, ref);
  assert.equal(original.code, 'CapturedRunExecutionFailed');
  assert.equal(original.primaryCode, 'MoonBitHostFailure');
  const data = original.primaryDiagnostic;
  assert(data !== null && typeof data === 'object', 'OriginalComputeResourceDiagnosticUnavailable');
  assert.deepEqual(Object.keys(data).sort(), ['budget', 'code', 'dimension', 'kind', 'phase', 'task']);
  assert.equal(data.code, 'MoonBitHostFailure');
  assert.equal(data.phase, 'local_managed_advance');
  assert.equal(data.kind, 'resource');
  assert(Number.isSafeInteger(data.task) && data.task >= 0 && data.task <= 2147483647);
  assert(['retained_bytes', 'execution_bytes'].includes(data.dimension));
  const setting = data.dimension === 'retained_bytes' ? 'retainedBytes' : 'executionBytes';
  const publicBudget = originalPublicBudget(terminal, data, memory[setting],
    `installation.requestMemory.${setting}`);
  return {...data, publicBudget, verified: true};
}

// Normal installed acceptance reads PUBLIC owner output, not an observer-only
// log. Compare quantities to that SAME typed refusal and the explicit selected
// policy. Never infer exact UTF8 demand from an intentionally bounded probe.
function originalPublicBudget(terminal: RunState, data: WorkDiagnostic, policy: number, setting: string) {
  const memory = data.kind === 'resource', dimension = memory ? data.dimension : data.kind;
  const message = terminal.terminal_error?.message!;
  assert.equal(terminal.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
  assert.equal(typeof message, 'string', 'Original public budget diagnosis required');
  const budget = data.budget;
  if (data.kind === 'control_work') {
    assert.equal(budget, undefined);
    assert(message.includes('requested_delta=unavailable; remaining=unavailable;'));
  } else {
    assert(budget && typeof budget === 'object', 'Original failed-time budget quantities required');
    assert.deepEqual(Object.keys(budget).sort(), ['policy', 'remaining', 'requested', 'requestedIsLowerBound']);
    for (const key of ['requested', 'remaining', 'policy'] as const) {
      assert.equal(typeof budget[key], 'string');
      assert(/^(?:0|[1-9][0-9]{0,18})$/u.test(budget[key]));
      assert(BigInt(budget[key]) <= 9223372036854775807n);
    }
    assert(BigInt(budget.requested) > BigInt(budget.remaining));
    assert(BigInt(budget.remaining) <= BigInt(budget.policy));
    assert.equal(budget.policy, String(policy));
    assert.equal(budget.requestedIsLowerBound, !memory);
    if (!memory) assert.equal(BigInt(budget.requested), BigInt(budget.remaining) + 1n);
    assert(message.includes(`requested_delta=${memory ? '' : '>='}${budget.requested}; remaining=${budget.remaining};`));
  }
  assert(message.startsWith(`Budget exceeded: phase=local_managed_advance; dimension=${dimension};`));
  assert(message.includes(`policy=${policy}; unit=${memory ? 'logical_bytes' : 'work_units'}; setting=${setting}.`));
  assert(message.includes(memory ? 'not process RSS' : 'not Program parsing/checking'));
  return {message, phase: 'local_managed_advance', dimension, setting,
    quantities: budget ?? 'unavailable', policy: String(policy)};
}

async function originalBudgetReread(client: Client, run: Execution, terminal: RunState, report: Report, span: Step) {
  const original = terminal.terminal_error;
  const after = await span('budget-status-after-retirement', () => run.status());
  const saved = await span('attach-original-failed-budget', () => client!.attach(run.ref));
  const restored = await span('same-original-failed-Saved-budget', () => saved.status());
  for (const state of [after, restored]) {
    assert.equal(state.status, 'failed'); assert.equal(state.result_available, false);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.revision, terminal.revision);
    assert.deepEqual(state.terminal_error, original);
  }
  report.publicBudgetReread = {sameHost: true, originalFailedRun: true,
    sameMessage: true, sameRevision: true, newSubmissions: 0};
}
async function sameHostSmallResult(client: Client, report: Report, span: Step, save: Save) {
  report.currentRunResult = {kind: 'source', purpose: 'small-after-refusal'};
  report.submits++;
  const run = await span('submit-small-after-refusal', () => client!.startSource('SELECT 7 AS n', {format: 'sql'}));
  await save(report.phase + '-small-ref-before-wait.json', run.ref);
  report.currentRunResult = {kind: 'run', ref: run.ref, purpose: 'small-after-refusal', complete: false};
  const terminal = await span('wait-small-after-refusal', () => run.wait());
  assert.equal(terminal.status, 'succeeded');
  const names = (terminal.next_action as ReadNextAction | undefined)?.results;
  assert(Array.isArray(names) && names.length === 1);
  report.currentRunResult = {...report.currentRunResult, resultName: names[0]};
  const rows = await span('all-small-after-refusal', () => run.result(names[0]).all());
  assert.deepEqual(rows, [{n: 7}]);
  report.currentRunResult!.complete = true;
  return {complete: true, rows, submits: 1};
}
async function createPreviousSavedResult(client: Client, report: Report, span: Step, save: Save) {
  report.currentRunResult = {kind: 'source', purpose: 'previous-Saved'};
  report.submits++;
  const run = await span('submit-previous-Saved', () => client!.startSource('SELECT 41 AS n', {format: 'sql'}));
  await save(report.phase + '-previous-Saved-ref-before-wait.json', run.ref);
  report.currentRunResult = {kind: 'run', ref: run.ref, purpose: 'previous-Saved', complete: false};
  const terminal = await span('wait-previous-Saved', () => run.wait());
  assert.equal(terminal.status, 'succeeded');
  const names = (terminal.next_action as ReadNextAction | undefined)?.results;
  assert(Array.isArray(names) && names.length === 1);
  report.currentRunResult.resultName = names[0];
  assert.deepEqual(await span('all-previous-Saved-before-refusal', () => run.result(names[0]).all()), [{n: 41}]);
  report.currentRunResult!.complete = true;
  report.previousSavedCreated = true;
  return {ref: run.ref, resultName: names[0]};
}
async function readPreviousSavedResult(client: Client, previous: SavedResult, report: Report, span: Step) {
  report.currentRunResult = {kind: 'saved', ref: previous.ref, resultName: previous.resultName, complete: false};
  const run = await span('attach-previous-Saved-after-refusal', () => client!.attach(previous.ref));
  const rows = await span('previous-Saved-FIRST-after-refusal', () => run.result(previous.resultName).all());
  assert.deepEqual(rows, [{n: 41}]);
  assert.equal((await span('previous-Saved-status-AFTER-read', () => run.status())).status, 'succeeded');
  report.currentRunResult!.complete = true;
  return {complete: true, rows, submits: 0};
}
function exactRows(rows: readonly unknown[], count: number) {
  assert.equal(rows.length, count);
  for (const row of rows) assert.deepEqual(row, {n: 0});
}
async function drainOriginalRows(result: NamedResult, expected: number) {
  let rows = 0;
  for await (const row of result.rows()) {assert.deepEqual(row, {n: 0}); rows++;}
  assert.equal(rows, expected, 'The original stream must reach EOF with every expected row');
  return {rows, complete: true};
}
// The installed Host emits this existing typed Common projection. An error
// code, an error.capacity property, or a failed quote without amounts is not
// this witness. These comparisons check evidence, not resource admission.
function originalBudgetRefusal(observations: readonly CapacityObservation[], receipt: Receipt, memory: RequestMemory) {
  // These absences alone prove nothing. The same failed snapshot's typed
  // diagnostic below identifies the pre-exchange boundary independently.
  assert.equal(receipt.outcome, undefined);
  assert.equal(receipt.input, undefined);
  assert.equal(receipt.attempt, undefined);
  assert.equal(observations.length, 1, 'Require one actual snapshot-capacity diagnostic');
  const original = observations[0]!;
  assert.equal(original?.phase, 'request_snapshot');
  assert(['retention', 'execution'].includes(original.dimension));
  const fields = ['requiredRetentionBytes', 'requiredExecutionBytes',
    'availableRetentionBytes', 'availableExecutionBytes'] as const;
  assert.deepEqual(Object.keys(original).sort(), ['phase', 'dimension', ...fields].sort());
  const amounts = fields.map(name => {
    const value = original[name];
    assert.equal(typeof value, 'string');
    assert(value.length <= 19);
    assert(/^(?:0|[1-9][0-9]*)$/u.test(value));
    const amount = BigInt(value); assert(amount <= 9223372036854775807n);
    return amount;
  });
  const [requiredRetention, requiredExecution, availableRetention, availableExecution] = amounts;
  assert(availableRetention <= BigInt(memory.retainedBytes));
  assert(availableExecution <= BigInt(memory.executionBytes));
  assert(original.dimension === 'retention' ? requiredRetention > availableRetention
    : requiredRetention <= availableRetention && requiredExecution > availableExecution);
  return {...original, outcome: 'pre_send_capture', classification: 'resource_limit', verified: true};
}
let client: Client | undefined, failed = false, primary: unknown;
const cleanup: unknown[] = [], programs: string[] = [];
const capacityObservations: CapacityObservation[] = report.capacityObservations = [];
const workObservations: DispatchObservation[] = report.workObservations = [];
try {
  // Explicit finite policy for this authored SQL's measured semantic work.
  // Both capture and the same-original Saved process select the same Host input.
  report.sourceFreeMaxWork = phase.startsWith('large-row-') ? 100000000 : phase === 'work-recovery' ? 100000 : 30000000;
  const memory = phase === 'budget' ? 32768 : phase === 'memory-recovery' ? 268435456
    : phase === 'accepted-memory-recovery' ? 536870912 : 1073741824;
  report.requestMemory = {retainedBytes: memory, executionBytes: memory};
  client = await span('open', () => open({stateDir, installation: {
    sourceFreeMaxWork: report.sourceFreeMaxWork,
    requestMemory: report.requestMemory,
    ...(['budget', 'memory-recovery', 'work-recovery', 'accepted-memory-recovery'].includes(phase) ? {authorization: {observe(name: string, detail: unknown) {
      // A second delivery already fails the exact-one requirement. Bound the
      // retained diagnostic input even if an implementation repeats it.
      if (name === 'preparation_capacity_refused' && capacityObservations.length < 2) {
        capacityObservations.push(detail as CapacityObservation);
      }
      if (name === 'dispatch_failed' && workObservations.length < 2) workObservations.push(detail as DispatchObservation);
    }}} : {}),
  }}));
  if (phase === 'budget') {
    await span('submit-budget-refusal', async () => {
      const document = oversizedRowProgram();
      report.budgetInput = {utf8Bytes: Buffer.byteLength(document, 'utf8'), utf16Units: document.length,
        arrayElements: 20000, original: 'budget-input-before-submit.json'};
      assert(report.budgetInput.utf8Bytes > memory);
      await save(report.budgetInput.original, {format: 'sql', document});
      let refused = false, original;
      report.submits++;
      try {
        const run = await client!.startSource(document, {format: 'sql'});
        report.budgetDisposition = 'run_returned';
        report.budgetRunTerminal = 'unobserved';
        report.budgetPublicOutcome = getSubmissionOutcome(run);
        await save('budget-unexpected-ref-before-close.json', run.ref);
      } catch (error) {refused = true; original = error;}
      assert(refused, 'The input-derived case requires actual snapshot refusal, not an unobserved returned Run');
      const receipt = {outcome: getSubmissionOutcome(original), input: getSubmissionInput(original),
        attempt: getSubmissionAttempt(original)};
      report.budgetPublicOutcome = receipt.outcome;
      report.budgetPublicAttempt = receipt.attempt;
      report.budgetInputPublished = receipt.input !== undefined;
      report.budgetDisposition = receipt.outcome?.kind ?? receipt.attempt?.kind ?? 'unclassified_failure';
      try {
        report.budgetRefusal = originalBudgetRefusal(capacityObservations,
          receipt, report.requestMemory!);
        report.budgetDisposition = 'pre_send_capture';
      } catch (error) {
        report.budgetControlFailure = {name: (error as FailureData | null | undefined)?.name, code: (error as FailureData | null | undefined)?.code};
        throw original; // Keep the actual public failure if its cause is unproved.
      }
      report.cases.push({inputUtf8Bytes: report.budgetInput.utf8Bytes,
        expectedRefusal: 'request_snapshot', complete: true});
    });
  } else if (phase === 'memory-recovery') {
    const previous = await createPreviousSavedResult(client, report, span, save);
    const document = memoryRecoveryProgram();
    report.memoryInput = {utf8Bytes: Buffer.byteLength(document), commentBytes: 8 * 1024 * 1024};
    let original, refused = false;
    report.submits++;
    await span('submit-memory-refusal', async () => {
      try {
        const run = await client!.startSource(document, {format: 'sql'});
        await save('memory-unexpected-ref-before-close.json', run.ref);
      } catch (error) {original = error; refused = true;}
    });
    assert(refused, 'Require actual original memory refusal before a Run');
    const receipt = {outcome: getSubmissionOutcome(original), input: getSubmissionInput(original),
      attempt: getSubmissionAttempt(original)};
    try {report.memoryRefusal = originalBudgetRefusal(capacityObservations, receipt, report.requestMemory!);}
    catch {throw original;}
    assert.equal(workObservations.length, 0);
    report.resourceRecovery = await sameHostSmallResult(client, report, span, save);
    report.previousSaved = await readPreviousSavedResult(client, previous, report, span);
    report.cases.push({expectedRefusal: 'request_snapshot', complete: true});
  } else if (phase === 'work-recovery') {
    const previous = await createPreviousSavedResult(client, report, span, save);
    report.submits++;
    const run = await span('submit-work-refusal', () => client!.startSource(collectionProgram(100000), {format: 'sql'}));
    await save('work-ref-before-wait.json', run.ref);
    report.currentRunResult = {kind: 'run', ref: run.ref, purpose: 'work-refusal', complete: false};
    const terminal = await span('wait-work-refusal', () => run.wait());
    report.workRunTerminal = {status: terminal.status, result_available: terminal.result_available};
    report.workDiagnosticAvailable = workObservations[0]?.primaryDiagnostic !== undefined;
    report.workRefusal = await span('verify-work-refusal', async () =>
      originalControlWorkRefusal(workObservations, run.ref, terminal, report.sourceFreeMaxWork!));
    await originalBudgetReread(client, run, terminal, report, span);
    assert.equal(capacityObservations.length, 0, 'Do not relabel memory refusal as control work');
    report.resourceRecovery = await sameHostSmallResult(client, report, span, save);
    report.previousSaved = await readPreviousSavedResult(client, previous, report, span);
    report.cases.push({expectedRefusal: report.workRefusal.kind, complete: true});
  } else if (phase === 'accepted-memory-recovery') {
    const previous = await createPreviousSavedResult(client, report, span, save);
    report.currentRunResult = {kind: 'source', purpose: 'accepted-memory', count: 100000};
    report.submits++;
    const run = await span('submit-accepted-memory', () => client!.startSource(collectionProgram(100000), {format: 'sql'}));
    await save('accepted-memory-ref-before-wait.json', run.ref);
    report.acceptedComputeRef = run.ref;
    report.originalRefRecordedBeforeWait = true;
    report.currentRunResult = {kind: 'run', ref: run.ref, purpose: 'accepted-memory', count: 100000, complete: false};
    const terminal = await span('wait-accepted-memory', () => run.wait());
    report.acceptedComputeTerminal = {status: terminal.status, result_available: terminal.result_available,
      physical_stop: terminal.control?.physical_stop};
    assert.equal(capacityObservations.length, 0, 'This control requires an accepted Run, not snapshot refusal');
    assert.equal(terminal.control?.physical_stop, 'confirmed', 'Unknown stop cannot authorize a recovery pass');
    if (terminal.status === 'succeeded') {
      assert.equal(terminal.result_available, true);
      const names = (terminal.next_action as ReadNextAction | undefined)?.results;
      assert(Array.isArray(names) && names.length === 1);
      exactRows(await span('all-accepted-memory-100000', () => run.result(names[0]).all()), 100000);
      assert.equal(workObservations.length, 0);
      report.cases.push({count: 100000, disposition: 'succeeded', rows: 100000, complete: true});
    } else {
      report.acceptedMemoryRefusal = await span('verify-accepted-memory-refusal', async () =>
        originalAcceptedMemoryRefusal(workObservations, run.ref, terminal, report.requestMemory!));
      await originalBudgetReread(client, run, terminal, report, span);
      report.cases.push({count: 100000, disposition: 'resource_refused', complete: true});
    }
    report.currentRunResult!.complete = true;
    report.resourceRecovery = await sameHostSmallResult(client, report, span, save);
    report.previousSaved = await readPreviousSavedResult(client, previous, report, span);
  } else if (phase === 'large-row-capture' || phase === 'large-row-saved') {
    const capturing = phase === 'large-row-capture';
    const original: {cases: CollectionCase[]} = capturing ? {cases: []} : JSON.parse(await readFile(handoffPath, 'utf8'));
    if (!capturing) assert.deepEqual(original.cases.map(value => value.id), ['one-row', 'many-rows']);
    for (const id of ['one-row', 'many-rows']) {
      const programPath = join(process.cwd(), `collection-large-row16-${id}.sql`);
      let run: Execution, resultName: string;
      if (capturing) {
        await writeFile(programPath, largeRow16Program(id), {flag: 'wx'}); programs.push(programPath);
        const document = await readFile(programPath, 'utf8');
        report.currentRunResult = {kind: 'source', purpose: id}; report.submits++;
        run = await span(`submit-large-row16-${id}`, () => client!.startSource(document, {format: 'sql'}));
        await save(`large-row16-ref-before-wait-${id}.json`, run.ref);
        report.currentRunResult = {kind: 'run', ref: run.ref, purpose: id, complete: false};
        const terminal = await span(`wait-large-row16-${id}`, () => run.wait());
        // Preserve the returned failure before an assertion/first close can
        // obscure it. This is bounded diagnostic DATA from this SAME wait.
        report.currentRunResult.terminal = {status: terminal.status,
          result_available: terminal.result_available, physical_stop: terminal.control?.physical_stop,
          ...(terminal.terminal_error ? {terminal_error: {code: terminal.terminal_error.code,
            message: terminal.terminal_error.message?.slice(0, 8192),
            messageTruncated: (terminal.terminal_error.message?.length ?? 0) > 8192}} : {})};
        (report.largeRowTerminals ??= []).push({id, status: terminal.status, resultAvailable: terminal.result_available, physicalStop: terminal.control?.physical_stop});
        assert.equal(terminal.control?.physical_stop, 'confirmed');
        assert.equal(terminal.status, 'succeeded');
        const names = (terminal.next_action as ReadNextAction | undefined)?.results;
        assert(Array.isArray(names) && names.length === 1); resultName = names[0];
      } else {
        await assert.rejects(readFile(programPath), {code: 'ENOENT'});
        const saved = original.cases.find(value => value.id === id)!;
        assert(saved.ref !== undefined && typeof saved.resultName === 'string' && saved.resultName.length);
        report.currentRunResult = {kind: 'saved', ref: saved.ref, resultName: saved.resultName, purpose: id, complete: false};
        run = await span(`attach-large-row16-${id}`, () => client!.attach(saved.ref!)); resultName = saved.resultName;
      }
      const result = run.result(resultName);
      const rows = await span(`all-large-row16-${id}`, () => result.all());
      const quantities = exactLargeRow16Rows(rows, id);
      if (capturing && id === 'one-row') {
        await span('large-row16-explicit-refusal', () => assert.rejects(
          result.all({maxRowWireBytes: 16777216}), {code: 'ResultRowWireLimit'}));
        exactLargeRow16Rows(await span('large-row16-SAME-Run-recovery', () => result.all()), id);
        report.explicitRefusal = 'ResultRowWireLimit'; report.sameRunRecovery = true;
      }
      if (!capturing) assert.equal((await span(`status-AFTER-large-row16-${id}`, () => run.status())).status, 'succeeded');
      const completed = {id, ref: run.ref, resultName, ...quantities, complete: true};
      if (!capturing) assert.deepEqual(completed, original.cases.find(value => value.id === id));
      report.cases.push(completed); report.currentRunResult!.complete = true;
      if (capturing) {original.cases.push(completed); await save(handoffPath, original);}
    }
    assert.equal(report.submits, capturing ? 2 : 0);
    if (!capturing) report.originalProgramsAbsent = true;
  } else if (phase === 'capture') {
    for (const count of counts) {
      const programPath = join(process.cwd(), `collection-${count}.sql`);
      await writeFile(programPath, collectionProgram(count), {flag: 'wx'}); programs.push(programPath);
      const document = await readFile(programPath, 'utf8');
      report.currentRunResult = {kind: 'source', count};
      report.submits++;
      const run = await span(`submit-${count}`, () => client!.startSource(
        document, {format: 'sql'}));
      // Persist the actual original before wait, even if that wait later fails.
      await save(`ref-before-wait-${count}.json`, run.ref);
      report.currentRunResult = {kind: 'run', ref: run.ref, count, complete: false};
      const state = await span(`wait-${count}`, () => run.wait());
      assert.equal(state.status, 'succeeded');
      const names = (state.next_action as ReadNextAction | undefined)?.results;
      assert(Array.isArray(names) && names.length === 1, 'Require the actual sole Named Result');
      report.currentRunResult.resultName = names[0];
      const result = run.result(names[0]);
      exactRows(await span(`all-${count}`, () => count === 10001
        ? result.all({maxRows: count}) : result.all()), count);
      report.currentRunResult!.complete = true;
      report.cases.push({count, ref: run.ref, resultName: names[0], complete: true});
      if (count === 100000) {
        report.fullStream = await span('rows-100000-FULL', () => drainOriginalRows(result, count));
        await assert.rejects(result.all({maxRows: 7}), {code: 'ResultRetainedLimit'});
        await assert.rejects(result.all({maxRetainedValueBytes: 500}), {code: 'ResultRetainedLimit'});
        await assert.rejects(result.all({maxWireBytes: 20}), {code: 'ResultWireLimit'});
        await assert.rejects(result.all({maxRowWireBytes: 2}), {code: 'ResultRowWireLimit'});
        await assert.rejects(result.all({maxRowRetainedValueBytes: 8}), {code: 'ResultRowRetainedLimit'});
        let validated = 0;
        const shrinking = {'~standard': {version: 1 as const, vendor: 'collection-control', validate(row: unknown) {
          assert.deepEqual(row, {n: 0}); validated++; delete (row as {n?: number}).n; return {value: null};
        }}};
        await assert.rejects(result.all(shrinking, {maxRetainedValueBytes: 500}), {code: 'ResultRetainedLimit'});
        assert.equal(validated, 1, 'Charge the original decoded row before application mutation');
        let batches = 0;
        for await (const batch of result.batches({maxBatchRows: 2, maxBatchRetainedValueBytes: 1000})) {
          exactRows(batch, 2);
          if (++batches === 3) break;
        }
        assert.equal(batches, 3);
        await assert.rejects(async () => {
          for await (const _batch of result.batches({maxBatchRetainedValueBytes: 8})) {
            assert.fail('An oversized row cannot enter the caller batch');
          }
        }, {code: 'ResultBatchLimit'});
        let seen = 0;
        for await (const row of result.rows()) {assert.deepEqual(row, {n: 0}); seen++; break;}
        assert.equal(seen, 1);
        const controller = new AbortController(); let cancelledRows = 0;
        const cancelling = {'~standard': {version: 1 as const, vendor: 'collection-control', validate(row: unknown) {
          assert.deepEqual(row, {n: 0}); cancelledRows++; controller.abort(); return {value: row};
        }}};
        await assert.rejects(result.all(cancelling, {signal: controller.signal}));
        assert.equal(cancelledRows, 1, 'Cancel this original reader without cancelling or resubmitting its Run');
        report.controls = {tighterRows: true, collectionBytes: true, wireBytes: true, rowWireBytes: true,
          rowBytes: true, originalChargeBeforeValidation: true, boundedBatches: true,
          batchBytes: true, earlyBreak: true, readerCancellation: true};
        await save(handoffPath, {ref: run.ref, resultName: names[0], count});
      }
    }
    assert.deepEqual(report.cases.map(value => value.count), counts);
    // Few rows can still exceed the decoded per-row budget. Keep wire small
    // while exercising the same public SQL array constructor and SDK guard.
    const oversizedProgram = join(process.cwd(), 'collection-oversized-row.sql');
    await writeFile(oversizedProgram, oversizedRowProgram(), {flag: 'wx'});
    programs.push(oversizedProgram); report.submits++;
    const document = await readFile(oversizedProgram, 'utf8');
    report.currentRunResult = {kind: 'source', purpose: 'oversized-row'};
    const run = await span('submit-oversized-row', () => client!.startSource(document, {format: 'sql'}));
    await save('ref-before-wait-oversized-row.json', run.ref);
    report.currentRunResult = {kind: 'run', ref: run.ref, purpose: 'oversized-row', complete: false};
    const state = await span('wait-oversized-row', () => run.wait());
    assert.equal(state.status, 'succeeded');
    const names = (state.next_action as ReadNextAction | undefined)?.results;
    assert(Array.isArray(names) && names.length === 1, 'Require the actual sole oversized-row Named Result');
    report.currentRunResult.resultName = names[0];
    await span('all-oversized-row-refusal', () => assert.rejects(run.result(names[0]).all({maxRowRetainedValueBytes: 1048576}), {code: 'ResultRowRetainedLimit'}));
    report.currentRunResult!.complete = true;
    report.oversizedRow = {rows: 1, arrayElements: 20000, maxRowRetainedValueBytes: 1048576, expectedRefusal: 'ResultRowRetainedLimit', complete: true};
    const largePath = join(process.cwd(), 'collection-large-row.sql');
    await writeFile(largePath, largeRowProgram(), {flag: 'wx'});
    programs.push(largePath); report.submits++;
    const largeDocument = await readFile(largePath, 'utf8');
    report.currentRunResult = {kind: 'source', purpose: 'large-row'};
    const large = await span('submit-large-row', () => client!.startSource(largeDocument, {format: 'sql'}));
    await save('ref-before-wait-large-row.json', large.ref);
    report.currentRunResult = {kind: 'run', ref: large.ref, purpose: 'large-row', complete: false};
    const largeState = await span('wait-large-row', () => large.wait());
    assert.equal(largeState.status, 'succeeded');
    const largeNames = (largeState.next_action as ReadNextAction | undefined)?.results;
    assert(Array.isArray(largeNames) && largeNames.length === 1);
    const expectedLarge = Object.fromEntries(Array.from({length: 17}, (_, n) => [`f${n}`, 'x'.repeat(64000)]));
    const largeResult = large.result(largeNames[0]);
    const largeRows = await span('all-large-row', () => largeResult.all());
    assert.deepEqual(largeRows, [expectedLarge]);
    const largeWireBytes = Buffer.byteLength(JSON.stringify(largeRows[0]));
    assert.equal(largeWireBytes, 1088144);
    await span('large-row-explicit-refusal', () => assert.rejects(
      largeResult.all({maxRowWireBytes: 1048576}), {code: 'ResultRowWireLimit'}));
    assert.deepEqual(await span('large-row-SAME-Run-recovery', () => largeResult.all()), [expectedLarge]);
    report.currentRunResult!.complete = true;
    report.largeRow = {ref: large.ref, resultName: largeNames[0],
      rows: 1, fields: 17, textUnitsPerField: 64000, wireBytes: largeWireBytes,
      aboveLegacyRowWireBytes: 1048576, explicitRefusal: 'ResultRowWireLimit', sameRunRecovery: true, complete: true};
    // Extend the original handoff only after this actual Run's full read and
    // refusal/recovery checks. Keep the independent 100000-row original too.
    const original: Handoff = JSON.parse(await readFile(handoffPath, 'utf8'));
    await save(handoffPath, {...original, largeRow: {ref: large.ref, resultName: largeNames[0],
      rows: 1, fields: 17, textUnitsPerField: 64000, wireBytes: largeWireBytes}});
  } else {
    const original: Handoff = JSON.parse(await readFile(handoffPath, 'utf8'));
    assert.equal(original.count, 100000);
    report.currentRunResult = {kind: 'saved', ref: original.ref, resultName: original.resultName, count: original.count, complete: false};
    const run = await span('attach', () => client!.attach(original.ref));
    exactRows(await span('original-Saved-FIRST', () => run.result(original.resultName).all()), original.count);
    assert.equal((await span('status-AFTER-Saved', () => run.status())).status, 'succeeded');
    assert.equal(report.submits, 0);
    report.currentRunResult!.complete = true;
    report.cases.push({count: original.count, complete: true});
    if (original.largeRow !== undefined) {
      const large = original.largeRow;
      assert.deepEqual(Object.keys(large).sort(),
        ['fields', 'ref', 'resultName', 'rows', 'textUnitsPerField', 'wireBytes']);
      assert.equal(large.rows, 1); assert.equal(large.fields, 17);
      assert.equal(large.textUnitsPerField, 64000); assert.equal(large.wireBytes, 1088144);
      assert(large.ref !== undefined && typeof large.resultName === 'string' && large.resultName.length > 0);
      report.currentRunResult = {kind: 'saved', ref: large.ref, resultName: large.resultName,
        purpose: 'large-row', complete: false};
      const retained = await span('attach-large-row', () => client!.attach(large.ref));
      const expectedLarge = Object.fromEntries(Array.from({length: 17}, (_, n) => [`f${n}`, 'x'.repeat(64000)]));
      const rows = await span('original-large-Saved-FIRST', () => retained.result(large.resultName).all());
      assert.deepEqual(rows, [expectedLarge]);
      assert.equal(Buffer.byteLength(JSON.stringify(rows[0])), 1088144);
      assert.equal((await span('large-status-AFTER-Saved', () => retained.status())).status, 'succeeded');
      assert.equal(report.submits, 0);
      report.currentRunResult!.complete = true;
      report.largeRow = {...large, complete: true};
    } else {
      // A later capture failure must not hide the earlier original small-row
      // Saved result. Its missing large-row prerequisite stays explicit; the
      // parent requires it whenever capture completed that large original.
      report.largeRow = {complete: false, unexecutedReason: 'Requires completed original large-row handoff'};
    }
  }
} catch (error) {failed = true; primary = error; report.primary = {name: (error as FailureData | null | undefined)?.name, code: (error as FailureData | null | undefined)?.code};}
finally {
  // Persist the original failure before close can wait indefinitely. This is
  // diagnostic DATA, never a physical stop/cleanup acknowledgement.
  report.diagnosticErrors ??= [];
  report.firstClose = client ? 'pending' : 'not-attempted';
  const persist = async (path: string, value: unknown) => {
    try {await save(path, value);}
    catch (error) {report.diagnosticErrors!.push({name: (error as FailureData | null | undefined)?.name, code: (error as FailureData | null | undefined)?.code});}
  };
  await persist(`${phase}.pending.json`, {...report,
    firstFailedStep: report.firstFailedStep ?? null, complete: false});
  if (client) try {
    report.firstCloseCalls++;
    await span('FIRST-close', () => client!.close()); report.firstClose = 'returned';
  } catch (error) {report.firstClose = 'threw'; cleanup.push(error);}
  if (report.firstClose === 'returned') try {
    const before = await observeRecordApprovalDescriptors([stateDir]); await setTimeout(100);
    const after = await observeRecordApprovalDescriptors([stateDir]);
    report.aliveScopedFD = {before: before.openPaths.length, after: after.openPaths.length};
    assert.deepEqual(report.aliveScopedFD, {before: 0, after: 0});
  } catch (error) {cleanup.push(error);}
  if (!failed && cleanup.length === 0 && (phase === 'capture' || phase === 'large-row-capture')) {
    report.originalProgramsRemovedAfterFirstClose = 0;
    try {
      await span('remove-original-Programs', async () => {
        for (const path of programs) {
          await unlink(path); report.originalProgramsRemovedAfterFirstClose!++;
        }
      });
    } catch (error) {cleanup.push(error);}
  }
  report.cleanup = cleanup.map(error => ({name: (error as FailureData | null | undefined)?.name, code: (error as FailureData | null | undefined)?.code}));
  report.complete = !failed && cleanup.length === 0 && report.diagnosticErrors.length === 0;
  await persist(`${phase}.pending.json`, {...report,
    firstFailedStep: report.firstFailedStep ?? null, complete: false});
  report.complete &&= report.diagnosticErrors.length === 0;
  await progress('complete');
  report.complete &&= report.diagnosticErrors.length === 0;
  await persist(`${phase}.observation.json`, report);
  report.complete &&= report.diagnosticErrors.length === 0;
}
console.log(JSON.stringify(report));
if (failed) throw primary;
if (cleanup.length) throw new AggregateError(cleanup, 'CollectionCleanupUnconfirmed');
if (report.diagnosticErrors.length) throw new Error('CollectionDiagnosticsFailed');
