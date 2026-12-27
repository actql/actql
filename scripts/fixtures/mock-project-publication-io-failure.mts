// Copy into one fresh authored two-Model Project with the original scoped-FD
// observer. Only public installed SDK/observation APIs are imported. The fault
// is an actual permission change to this Project's own Store staging directory,
// never an installed module patch or replacement Store/Model callback.
import assert from 'node:assert/strict';
import {chmodSync, closeSync, lstatSync, openSync, realpathSync, unlinkSync} from 'node:fs';
import {lstat, readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as pause} from 'node:timers/promises';
import {connect, type Client} from '@actql/node';
import type {RunState} from '@actql/sdk';
import type {BigIntStats, Stats} from 'node:fs';
import {createHostObservationConnection} from '@actql/local-node/observation';
import {observeRecordApprovalDescriptors} from './record-approval/scoped-fds.fixture.mjs';
import {stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';

type ErrorCode = {code?: string};
type Execution = Awaited<ReturnType<Client['startSource']>>;
// Resolve the copied module in the installed child, with its authored interface.
const {workflowObservationComplete} = await import(new URL('./work-observation.fixture.mjs', import.meta.url).href) as
  typeof import('../../adapters/host-node/fixtures/work-observation.fixture.mjs');
const [receiptPath] = process.argv.slice(2);
assert.equal(typeof receiptPath, 'string');
assert.equal(typeof process.getuid, 'function');
assert.notEqual(process.getuid!(), 0, 'Root permissions cannot exercise this refusal');
const save = (suffix: string, value: unknown) => writeFile(receiptPath + suffix,
  JSON.stringify(value, null, 2) + '\n', {mode: 0o600, flag: 'wx'});
const snapshot = (info: BigIntStats) => ({dev: String(info.dev), ino: String(info.ino),
  size: String(info.size), mtimeNs: String(info.mtimeNs)});
const target = async () => ({bytes: await readFile('mock/data.json', 'utf8'),
  file: snapshot(await lstat('mock/data.json', {bigint: true}))});
const roots = [resolve('.actql'), resolve('mock')];
assert((await lstat('.actql')).isDirectory()); // The fresh Project's adopted state.
const descriptorBefore = await observeRecordApprovalDescriptors(roots);
assert.equal(descriptorBefore.openPaths.length, 0);
const before = await target();
const counts = {sourceStarts: 0, modelStarts: 0, modelResponses: 0, modelSuccesses: 0, effectWrites: 0};
const responseCoordinates = new Map<string, Set<number>>();
let observedDefinition: string | undefined;
let originalDirectory: Stats | undefined, armed = false, restored = false,
  faultFailure: ErrorCode | undefined, faultFailed = false, probeCode: string | undefined;
let originalRun = false, targetUnchanged = false;
let client: Client | undefined, execution: Execution | undefined, primary: ErrorCode | undefined,
  failed = false, terminal: RunState | undefined;
let closeFailure: ErrorCode | undefined, closeFailed = false, closeReturned = false;
let reportFailure: ErrorCode | undefined, reportFailed = false;
const observationDeadline = AbortSignal.timeout(30_000);
// The combined Local Store creates payload allocations in this directory.
const staging = resolve('.actql/results');
const journal = resolve('.actql/state/client.sqlite3');
function restoreStaging() {
  if (!armed || restored) return;
  const current = lstatSync(staging);
  assert(current.isDirectory() && !current.isSymbolicLink());
  assert.equal(current.dev, originalDirectory!.dev);
  assert.equal(current.ino, originalDirectory!.ino);
  chmodSync(staging, originalDirectory!.mode & 0o777);
  restored = true;
}
function armStagingFailure() {
  assert.equal(realpathSync(staging), staging);
  const original = lstatSync(staging);
  assert(original.isDirectory() && !original.isSymbolicLink());
  assert.equal(original.uid, process.getuid!());
  assert((original.mode & 0o200) !== 0);
  originalDirectory = original;
  chmodSync(staging, original.mode & 0o555);
  armed = true;
  // Independently verify that this same process really lacks create permission.
  // A successful probe is a fixture failure, never evidence of Store refusal.
  const probe = resolve(staging, `publication-failure-probe-${process.pid}`);
  let refusal: ErrorCode | undefined;
  try {
    const fd = openSync(probe, 'wx', 0o600);
    closeSync(fd); unlinkSync(probe);
  } catch (error) {refusal = error as ErrorCode;}
  probeCode = refusal?.code;
  assert.equal(probeCode, 'EACCES');
}
const sqliteExec = DatabaseSync.prototype.exec;
stopAfterCommittedModelSettlement({stop(_, {attemptCid, slot, runDefinitionCid}) {
  try {
    observedDefinition ??= runDefinitionCid;
    assert.equal(runDefinitionCid, observedDefinition);
    const database = new DatabaseSync(journal, {readOnly: true});
    try {
      const row = database.prepare(`SELECT body FROM actql_records
        WHERE namespace = 'client_model_call_settlements' AND record_key = ?`).get(attemptCid);
      assert(row?.body instanceof Uint8Array);
      const settlement = JSON.parse(Buffer.from(row.body).toString('utf8')) as {
        attempt_cid: string; run_definition_cid: string; scope_cid: string; slot: number;
        evidence: {role: string}[];
      };
      assert.equal(settlement.attempt_cid, attemptCid);
      assert.equal(settlement.run_definition_cid, runDefinitionCid);
      assert.equal(settlement.slot, slot);
      assert.match(settlement.scope_cid, /^sha256:[a-f0-9]{64}$/u);
      const slots = responseCoordinates.get(settlement.scope_cid) ?? new Set<number>();
      assert(!slots.has(slot));
      slots.add(slot);
      responseCoordinates.set(settlement.scope_cid, slots);
      counts.modelResponses++;
      if (settlement.evidence.some(leaf => leaf.role === 'model_invocation_evidence')) counts.modelSuccesses++;
    } finally {database.close();}
    // The original publication may start as soon as the final settlement returns.
    if (counts.modelResponses === 4 && counts.modelSuccesses === 4 && responseCoordinates.size === 2 &&
        [...responseCoordinates.values()].every(slots => slots.size === 2 && slots.has(0) && slots.has(1))) {
      armStagingFailure();
    }
  } catch (error) {faultFailed = true; faultFailure ??= error as ErrorCode;}
}});
const observation = createHostObservationConnection({
  include: ['source', 'infer', 'effect', 'run'], correlation: {include: ['task', 'attempt']},
  events: {level: 'diagnostic'},
  deliver(record) {
    if (record.operation === 'source' && record.event === 'attempt_started') counts.sourceStarts++;
    if (record.operation === 'effect' && record.event === 'write_observed') counts.effectWrites++;
    if (record.operation === 'infer' && record.event === 'attempt_started') counts.modelStarts++;
  },
});
const publicState = (state: RunState | undefined) => state === undefined ? undefined : ({
  status: state.status, resultAvailable: state.result_available,
  physicalStop: state.control?.physical_stop,
  cancellationRequested: state.control?.cancellation_requested,
  terminalCode: state.terminal_error?.code,
});

async function waitForSavedFailure(ref: Execution['ref']): Promise<RunState> {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const original = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'");
    for (;;) {
      observationDeadline.throwIfAborted();
      assert.equal(faultFailed, false);
      for (const {body} of original.all()) {
        assert(body instanceof Uint8Array);
        const row = JSON.parse(Buffer.from(body).toString('utf8')) as {run_state_original?: string | null};
        if (row.run_state_original == null) continue;
        const saved = JSON.parse(row.run_state_original) as {run_definition_cid: string; state: string};
        if (saved.run_definition_cid !== ref.runDefinitionCid) continue;
        const state = JSON.parse(saved.state) as RunState;
        if (state.status === 'failed' && state.control?.physical_stop === 'confirmed') return state;
      }
      await pause(10, undefined, {signal: observationDeadline});
    }
  } finally {
    database.close();
  }
}

try {
  client = await connect({mode: 'local', profile: 'mock',
    installation: {directory: '.actql', observation}});
  const source = await readFile('deal-review.program.json', 'utf8');
  execution = await client.startSource(source, {format: 'json', stopBefore: 'commit'});
  await save('.started.json', {ref: execution.ref}); // Original, before wait.
  // The same mode fault also fences Read. Keep it until the original failure
  // and confirmed cleanup are durable, then observe through the public SDK.
  const saved = await waitForSavedFailure(execution.ref);
  assert.equal(armed, true);
  assert.equal(lstatSync(staging).mode & 0o200, 0);
  assert.equal(saved.result_available, false);
  await save('.saved-before-restoring.json', {ref: execution.ref, state: saved});
  restoreStaging();
  terminal = await execution.wait();
  assert.equal(terminal.run_id, saved.run_id);
  assert.equal(terminal.revision, saved.revision);
  await save('.wait.json', {ref: execution.ref, state: terminal});
  assert.equal(faultFailed, false);
  assert.equal(armed, true, 'No delivered fault is not a failed-publication test');
  assert.equal(execution.ref.runDefinitionCid, observedDefinition);
  assert.equal(counts.modelResponses, 4);
  assert.equal(responseCoordinates.size, 2);
  assert.equal(counts.modelSuccesses, 4);
  assert.equal(terminal.status, 'failed', 'Unknown/reconciliation is not expected refusal');
  assert.equal(terminal.result_available, false);
  assert.equal(terminal.control!.physical_stop, 'confirmed');
  assert.deepEqual(await target(), before);
  const same = await execution.status();
  assert.equal(same.run_id, terminal.run_id);
  assert.equal(same.status, 'failed');
  assert.equal(same.result_available, false);
  assert.equal(same.terminal_error?.code, terminal.terminal_error?.code);
  await save('.same-status.json', {ref: execution.ref, state: same});
  originalRun = true;
} catch (error) {failed = true; primary = error as ErrorCode;}
finally {DatabaseSync.prototype.exec = sqliteExec;}
// Restore the same directory even if the fault or durable observation failed.
try {restoreStaging();}
catch (error) {faultFailed = true; faultFailure ??= error as ErrorCode;}
try {
  await save('.before-close.json', {phase: 'publication-io-failure', pid: process.pid, failed,
    primaryCode: primary?.code, state: publicState(terminal), counts,
    fault: {armed, restored, failed: faultFailed, code: faultFailure?.code, probeCode},
    firstClose: {attempted: false, returned: false}});
} catch (error) {reportFailed = true; reportFailure = error as ErrorCode;}
if (client !== undefined) {
  try {await client.close(); closeReturned = true;}
  catch (error) {closeFailed = true; closeFailure = error as ErrorCode;}
}
const descriptorsAfter = await observeRecordApprovalDescriptors(roots);
const status = observation.status();
const observationComplete = workflowObservationComplete(status);
try {
  assert.equal(counts.sourceStarts, 2);
  assert.equal(counts.modelStarts, 4);
  assert.equal(counts.effectWrites, 0);
} catch (error) {failed = true; primary ??= error as ErrorCode;}
try {assert.deepEqual(await target(), before); targetUnchanged = true;}
catch (error) {failed = true; primary ??= error as ErrorCode;}
const passed = !failed && !closeFailed && !faultFailed && !reportFailed && closeReturned && restored &&
  descriptorsAfter.openPaths.length === 0 && observationComplete && originalRun && targetUnchanged;
const outcome = {mode: 'publication-io-failure', phase: 'publication-io-failure', pid: process.pid,
  originalRun, targetUnchanged, modelUnits: responseCoordinates.size, modelOccurrences: counts.modelResponses,
  status: passed ? 'passed' : 'failed',
  primaryCode: primary?.code, cleanupCode: closeFailure?.code, state: publicState(terminal), counts,
  reportCode: reportFailure?.code,
  fault: {armed, restored, failed: faultFailed, code: faultFailure?.code, probeCode},
  firstClose: {attempted: client !== undefined, returned: closeReturned},
  aliveScopedFD: {before: descriptorBefore.openPaths.length, after: descriptorsAfter.openPaths.length},
  observationComplete, observationStatus: status,
  qualification: 'Real filesystem permission fault and public failure/first close. Generic public status does not localize an internal primary cause; original component evidence remains separate.'};
await save('.outcome.json', outcome);
console.log(JSON.stringify(outcome));
if (!passed) process.exitCode = 1;
