// SAME ordinary project/Host, genuine request-memory refusal, then small work.
// This is a Request snapshot budget control, not a Model metadata budget claim.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {connect, type Client, type RunReference} from '@actql/node';
import {getSubmissionOutcome, getSubmissionInput, getSubmissionAttempt} from '@actql/sdk';
import {assertModelRequestSnapshotRefusal} from './model-control-observations.mjs';
import {observeRecordApprovalDescriptors} from './record-approval/scoped-fds.fixture.mjs';
// Resolve the copied module under this installed child's fixture directory.
const {workflowWorkObservation} = await import(new URL('./work-observation.fixture.mjs', import.meta.url).href) as
  typeof import('../../adapters/host-node/fixtures/work-observation.fixture.mjs');
type FixtureFailure = {code?: string; name?: string};
type WorkSnapshot = ReturnType<ReturnType<typeof workflowWorkObservation>['snapshot']>;
type BudgetOutcome = {
  kind: string; phase: string; pid: number; registeredMetadata: number; selectedModelTasks: number;
  submits: number; firstClose: {attempted: boolean; returned: boolean; state?: string};
  requestMemory: {retainedBytes: number; executionBytes: number};
  budgetInputBytes?: number; unexpectedRef?: RunReference; expectedRefusalCode?: string;
  budgetRefusal?: ReturnType<typeof assertModelRequestSnapshotRefusal>; controlFailureCode?: string;
  recoveryRef?: RunReference; smallTerminal?: {status: string; code?: string}; sameHostSmallResult?: boolean;
  primaryCode?: string; primaryName?: string; status?: string; diagnosticCode?: string; cleanupCode?: string;
  workObservation?: WorkSnapshot; aliveScopedFD?: {after: number};
};
const original = async (name: string) => JSON.parse(await readFile(resolve('.actql/source', name), 'utf8'));
const {native: {run: {request_memory: memory}}} = await original('run-installation.json');
const registry = await original('model-tasks.json');
const report: BudgetOutcome = {kind: 'model-registry-budget', phase: 'budget', pid: process.pid,
  registeredMetadata: Object.keys(registry.tasks).length,
  selectedModelTasks: 0, submits: 0, firstClose: {attempted: false, returned: false},
  requestMemory: {retainedBytes: memory.retained_bytes, executionBytes: memory.execution_bytes}};
const work = workflowWorkObservation(), capacity: Readonly<Record<string, unknown>>[] = [];
const save = () => writeFile('budget.pending.json', JSON.stringify(report) + '\n', {mode: 0o600});
let client: Client | undefined, primary: FixtureFailure | undefined, cleanup: FixtureFailure | undefined,
  diagnostic: FixtureFailure | undefined;
try {
  assert.equal(report.registeredMetadata, 129);
  assert.deepEqual(report.requestMemory, {retainedBytes: 268435456, executionBytes: 268435456});
  const expected = JSON.parse(await readFile('model-tasks.json', 'utf8'));
  for (const [task, path] of Object.entries<string>(expected.tasks)) {
    assert.deepEqual(await readFile(resolve('.actql/source', registry.tasks[task])), await readFile(path));
  }
  client = await connect({mode: 'local', project: await original('actql.config.json'), installation: {directory: '.actql',
    observation: work.connection,
    authorization: {observe(name: string, detail: unknown) {
      if (name === 'preparation_capacity_refused' && capacity.length < 2) capacity.push(detail as Readonly<Record<string, unknown>>);
    }}}});
  const document = '/*' + 'x'.repeat(8 * 1024 * 1024) + '*/ SELECT 7 AS n';
  report.budgetInputBytes = Buffer.byteLength(document);
  await writeFile('budget-original.sql', document, {flag: 'wx', mode: 0o600});
  let refusal: FixtureFailure | undefined;
  report.submits++;
  try {
    const unexpected = await client.startSource(document, {format: 'sql'});
    report.unexpectedRef = unexpected.ref;
    await writeFile('budget-unexpected-ref.json', JSON.stringify(unexpected.ref), {flag: 'wx', mode: 0o600});
  } catch (error) {refusal = error as FixtureFailure;}
  assert(refusal, 'Require the original Request snapshot refusal before admission');
  report.expectedRefusalCode = refusal.code;
  try {
    const input = getSubmissionInput(refusal);
    assert(input?.submissionRef);
    const lookup = await client.lookupSubmission(input.submissionRef);
    report.budgetRefusal = assertModelRequestSnapshotRefusal(capacity, {
      outcome: getSubmissionOutcome(refusal), input, lookup: lookup.kind,
      attempt: getSubmissionAttempt(refusal)}, report.requestMemory, document);
  } catch (error) {report.controlFailureCode = (error as FixtureFailure).code; throw refusal;}
  report.submits++;
  const run = await client.startSource('SELECT 7 AS n', {format: 'sql'});
  report.recoveryRef = run.ref;
  await save(); // Accepted original survives a failed wait or first close.
  const state = await run.wait();
  report.smallTerminal = {status: state.status, code: state.terminal_error?.code};
  await save();
  assert.equal(state.status, 'succeeded');
  const names = (state.next_action as {results?: string[]} | undefined)?.results;
  assert(Array.isArray(names) && names.length === 1);
  assert.deepEqual(await run.result(names[0]).all(), [{n: 7}]);
  report.sameHostSmallResult = true;
} catch (error) {primary = error as FixtureFailure; report.primaryCode = (error as FixtureFailure)?.code; report.primaryName = (error as FixtureFailure)?.name;}
report.firstClose = {attempted: client !== undefined, returned: false, state: client ? 'pending' : 'not-attempted'};
report.status = primary ? 'failed' : 'closing'; report.workObservation = work.snapshot();
try {await save();} catch (error) {diagnostic = error as FixtureFailure;}
if (client) try {await client.close(); report.firstClose = {attempted: true, returned: true};}
catch (error) {cleanup = error as FixtureFailure; report.cleanupCode = (error as FixtureFailure)?.code; report.firstClose.state = 'threw';}
try {
  const fd = await observeRecordApprovalDescriptors([resolve('.actql'), resolve('mock')]);
  report.aliveScopedFD = {after: fd.openPaths.length}; assert.equal(fd.openPaths.length, 0);
  report.workObservation = work.snapshot();
  assert.equal(report.workObservation.complete, true);
  for (const name of ['sourceAcquisitionStarts', 'modelCallStarts', 'effectReplacementReturns'] as const) {
    assert.equal(report.workObservation[name], 0);
  }
} catch (error) {diagnostic ??= error as FixtureFailure;}
report.status = primary || cleanup || diagnostic ? 'failed' : 'passed';
report.diagnosticCode = diagnostic?.code;
try {await save();} catch (error) {diagnostic ??= error as FixtureFailure; report.status = 'failed';}
console.log(JSON.stringify(report));
if (primary) throw primary;
if (cleanup) throw cleanup;
if (diagnostic) throw diagnostic;
