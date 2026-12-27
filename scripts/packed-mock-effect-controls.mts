// Required negative consumers of the SAME verified normal package installation.
// Each control owns a fresh original captured Run; no resubmit or private Host.
import assert from 'node:assert/strict';
import {mkdir, writeFile, readFile, copyFile, symlink, readlink, unlink} from 'node:fs/promises';
import {join, dirname} from 'node:path';
import {signedTwoModelDealReviewFiles} from './fixtures/deal-review-two-models.mjs';
import {verifyNodeBenchmarkPackages, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import type {assertRecordWorkflowWork} from '../adapters/host-node/fixtures/work-observation.fixture.mjs';

export const packedEffectControlCases = Object.freeze(['approve-deny', 'paused-cancel', 'changed-current', 'publication-io-failure'] as const);

type Mode = typeof packedEffectControlCases[number];
type Work = Parameters<typeof assertRecordWorkflowWork>[0];
type ObservationStatus = Partial<Record<'dropped' | 'budgetUnavailable' | 'queueOverflow' | 'deliveryFailed' |
  'limited' | 'queued' | 'active' | 'activeSegments', unknown>> & {
  closed: unknown; cleanupPending: unknown; repeated: number; loss?: Record<string, unknown> | null;
};
type ChildObservation = {
  mode?: unknown; pid: number; status?: unknown; primaryCode?: unknown;
  firstClose?: unknown; aliveScopedFD?: unknown; cleanupCode?: unknown; reportCode?: unknown;
  originalRun?: unknown; targetUnchanged?: unknown; counts?: unknown;
  modelUnits?: unknown; modelOccurrences?: unknown;
  state?: {status: unknown; resultAvailable: unknown; physicalStop: unknown};
  fault?: unknown; observationComplete?: unknown; observationStatus?: ObservationStatus;
  workObservation?: Work; refusal?: unknown; reviewRestored?: boolean; runStatus?: unknown; cancellationKind?: unknown;
  physicalStop?: unknown; resultAvailable?: unknown; currentChanged?: unknown; staleApprovalRefused?: unknown;
  terminalCode?: unknown;
  step?: unknown; phase?: unknown; firstFailedStep?: unknown; event?: unknown; originalImportFailed?: unknown;
  effectInputRetirement?: {bytes: number; objects: number; firstClose: boolean};
  effectInputReopened?: {close: string; open: string};
};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type CommandResult = {pid: number; code: number | null; signal?: NodeJS.Signals | null; stdout: string};
type CommandFailure = {commandResult?: CommandResult};
type PhaseRecord = {
  phase: string; completed: boolean; startedAt: string; endedAt?: string;
  pid?: number; exitCode?: number | null; signal?: NodeJS.Signals | null;
  actual?: ChildObservation; error?: Failure; partialObservation?: unknown;
};
type ControlRecord = {
  mode: Mode; completed: boolean; status: string;
  phases?: PhaseRecord[]; error?: Failure; unexecutedReason?: string;
};
type ExecutionOptions = {
  prepared: {manifest: BenchmarkPackageManifest; manifestPath: string; consumer: string};
  root: string; repository: string;
  command: (executable: string, args: string[], options: {cwd: string; name: string; timeout: number; env: NodeJS.ProcessEnv}) =>
    CommandResult | PromiseLike<CommandResult>;
  adopt: (project: string, env: NodeJS.ProcessEnv) => Promise<void>;
};

export function assertMockEffectControlOutcome(actual: ChildObservation, mode: Mode, pid: number) {
  assert(packedEffectControlCases.includes(mode));
  assert.equal(actual.mode, mode); assert.equal(actual.pid, pid);
  assert.equal(actual.status, 'passed'); assert.equal(actual.primaryCode, undefined);
  assert.deepEqual(actual.firstClose, {attempted: true, returned: true});
  assert.deepEqual(actual.aliveScopedFD, {before: 0, after: 0});
  if (mode === 'publication-io-failure') {
    assert.equal(actual.cleanupCode, undefined); assert.equal(actual.reportCode, undefined);
    assert.equal(actual.originalRun, true); assert.equal(actual.targetUnchanged, true);
    assert.deepEqual(actual.counts, {sourceStarts: 2, modelStarts: 4, modelResponses: 4, modelSuccesses: 4, effectWrites: 0});
    assert.equal(actual.modelUnits, 2); assert.equal(actual.modelOccurrences, 4);
    assert.equal(actual.state?.status, 'failed'); assert.equal(actual.state!.resultAvailable, false);
    assert.equal(actual.state!.physicalStop, 'confirmed');
    assert.deepEqual(actual.fault, {armed: true, restored: true, failed: false, probeCode: 'EACCES'});
    assert.equal(actual.observationComplete, true);
    const status = actual.observationStatus;
    assert.equal(status?.closed, true); assert.equal(status!.cleanupPending, false);
    assert(Number.isSafeInteger(status!.repeated) && status!.repeated >= 0);
    for (const name of ['dropped', 'budgetUnavailable', 'queueOverflow', 'deliveryFailed',
      'limited', 'queued', 'active', 'activeSegments'] as const) assert.equal(status![name], 0, name);
    assert(status!.loss !== undefined && status!.loss !== null);
    assert(Object.values(status!.loss!).every(value => value === 0));
    return;
  }
  const work = actual.workObservation;
  assert.equal(work?.complete, true, 'Missing or lossy observation cannot prove zero writes');
  assert.equal(work!.sourceAcquisitionStarts, 0);
  assert.equal(work!.modelCallStarts, 0);
  assert.equal(work!.effectReplacementReturns, 0);
  assert.equal(actual.targetUnchanged, true);
  assert.equal(actual.originalRun, true);
  if (mode === 'approve-deny') {
    assert.deepEqual(actual.refusal, {code: 'CheckpointLookupUnavailable'});
    assert.equal(actual.reviewRestored, true);
    assert.equal(actual.runStatus, 'waiting_checkpoint');
  } else if (mode === 'paused-cancel') {
    assert.equal(actual.cancellationKind, 'accepted');
    assert.equal(actual.runStatus, 'cancelled');
    assert.equal(actual.physicalStop, 'confirmed'); assert.equal(actual.resultAvailable, false);
    assert.deepEqual(actual.effectInputReopened, {close: 'reclaiming', open: 'reclaimed'});
  } else {
    assert.equal(actual.currentChanged, true);
    assert.equal(actual.runStatus, 'failed');
    assert.deepEqual(actual.refusal, {available: true, code: 'EffectTargetVersionMismatch',
      kind: 'target_version_mismatch', phase: 'effect_apply_preflight'});
    assert.equal(actual.staleApprovalRefused, true);
    assert.equal(actual.terminalCode, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
    assert.equal(actual.physicalStop, 'confirmed');
    assert.equal(actual.resultAvailable, false);
    // The sealed owner holds the encrypted public Result. Its two rows are
    // 604 bytes before the envelope, as in the successful approval control.
    assert.deepEqual(actual.effectInputRetirement, {bytes: 128 + 4 * Math.ceil(604 / 3), objects: 1, firstClose: true});
  }
}

async function runControl({prepared, root, repository, command, adopt, record}: ExecutionOptions & {record: ControlRecord}) {
  const {mode} = record;
  assert(packedEffectControlCases.includes(mode));
  await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
  const project = join(root, `mock-effect-control-${mode}`); await mkdir(project);
  const home = join(project, 'operator-home');
  await mkdir(home, {mode: 0o700});
  const env = {...process.env, HOME: home};
  for (const [name, bytes] of Object.entries(signedTwoModelDealReviewFiles())) {
    await mkdir(dirname(join(project, name)), {recursive: true});
    await writeFile(join(project, name), bytes, {flag: 'wx'});
  }
  for (const [source, target] of [
    ['adapters/host-node/fixtures/mock-project-effect-public.mjs', 'capture-original.mjs'],
    ['adapters/host-node/fixtures/work-observation.fixture.mjs', 'work-observation.fixture.mjs'],
    ['adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs', 'mock-project-effect-protocol.fixture.mjs'],
    ['scripts/fixtures/mock-project-effect-control-capture.mjs', 'capture.mjs'],
    ['scripts/fixtures/mock-project-effect-cancel-public.mjs', 'control.mjs'],
    ['scripts/fixtures/observe-effect-input-retirement.mjs', 'observe-effect-input-retirement.mjs'],
    ['scripts/fixtures/combined-effect-input-retirement-public.mjs', 'combined-effect-input-retirement-public.mjs'],
    ['adapters/host-node/fixtures/sqlite-open-record.fixture.mjs', 'sqlite-open-record.fixture.mjs'],
    ['scripts/fixtures/record-approval/scoped-fds.fixture.mjs', 'record-approval/scoped-fds.fixture.mjs'],
    ...(mode === 'publication-io-failure'
      ? [['scripts/fixtures/mock-project-publication-io-failure.mjs', 'publication-failure.mjs'],
        ['scripts/fixtures/committed-model-settlement.fixture.mjs', 'committed-model-settlement.fixture.mjs']] : []),
  ]) {
    await mkdir(dirname(join(project, target)), {recursive: true});
    await copyFile(join(repository, source), join(project, target));
  }
  const software = join(prepared.consumer, 'node_modules'), alias = join(project, 'node_modules');
  await symlink(software, alias, 'dir');
  let failed = false, primary: unknown;
  try {
    await adopt(project, env);
    const handoff = join(project, 'handoff.json');
    for (const phase of mode === 'publication-io-failure' ? ['publication-failure'] : ['capture', 'control']) {
      const observation: PhaseRecord = {phase, completed: false, startedAt: new Date().toISOString()};
      record.phases!.push(observation);
      const path = join(project, `${phase}.observation.json`);
      await writeFile(path, JSON.stringify(observation, null, 2) + '\n', {flag: 'wx'});
      try {
        const result = await command(process.execPath, phase === 'publication-failure'
          ? [join(project, 'publication-failure.mjs'), handoff] : phase === 'capture'
          ? [join(project, 'capture.mjs'), 'capture', handoff, 'deal-review-mock', 'two-models', 'original-run-control']
          : [join(project, 'control.mjs'), handoff, mode],
        {cwd: project, name: `effect-control-${mode}-${phase}`, timeout: 30_000, env});
        Object.assign(observation, {pid: result.pid, exitCode: result.code, signal: result.signal ?? null});
        assert.equal(result.code, 0); assert.equal(result.signal ?? null, null);
        const rows = result.stdout.trim().split('\n').map(line => JSON.parse(line) as ChildObservation);
        observation.actual = rows.at(-1);
        if (phase === 'capture') {
          assert.equal(rows.filter(row => row.step && row.status === 'passed').length, 10);
          const captured = rows.find(row => row.phase === 'capture' && row.firstClose);
          assert.equal(captured!.status, 'passed'); assert.equal(captured!.firstFailedStep, null);
          assert.deepEqual(captured!.firstClose, {attempted: true, returned: true});
          assert.equal(captured!.workObservation!.complete, true);
          assert.equal(captured!.workObservation!.sourceAcquisitionStarts, 2);
          assert.equal(captured!.workObservation!.modelCallStarts, 4);
          assert.equal(captured!.workObservation!.effectReplacementReturns, 0);
          assert.equal(observation.actual!.event, 'after-original-module');
          assert.equal(observation.actual!.originalImportFailed, false);
          assert.equal(observation.actual!.pid, result.pid);
          assert.deepEqual(observation.actual!.aliveScopedFD, {after: 0});
        } else assertMockEffectControlOutcome(observation.actual!, mode, result.pid);
        observation.completed = true;
      } catch (error) {
        observation.error = nodeBenchmarkFailure(error);
        const result = (error as CommandFailure).commandResult;
        if (result) {
          Object.assign(observation, {pid: result.pid, exitCode: result.code ?? null, signal: result.signal ?? null});
          try {
            const actual = JSON.parse(result.stdout.trim().split('\n').at(-1)!) as ChildObservation;
            if (phase !== 'capture' && actual.pid === result.pid && actual.mode === mode) observation.actual = actual;
          } catch { /* An absent final observation is not a successful close. */ }
        }
        // Keep an actual same-child pre-close primary when the final result or
        // first close is unobserved. Never infer success from process exit.
        if (phase !== 'capture') try {
          const partial = JSON.parse(await readFile(handoff + (phase === 'publication-failure'
            ? '.before-close.json' : '.cancel.before-close.json'), 'utf8'));
          assert.equal(partial.pid, (error as CommandFailure).commandResult?.pid);
          observation.partialObservation = partial;
        } catch { /* The original failure remains primary. */ }
        throw error;
      } finally {
        observation.endedAt = new Date().toISOString();
        await writeFile(path, JSON.stringify(observation, null, 2) + '\n');
      }
    }
  } catch (error) {failed = true; primary = error;}
  finally {
    try {assert.equal(await readlink(alias), software); await unlink(alias);}
    catch (cleanup) {
      if (failed) throw new AggregateError([primary, cleanup], 'MockEffectControlCleanupFailed', {cause: primary});
      throw cleanup;
    }
  }
  if (failed) throw primary;
}

export async function runMockEffectControls({prepared, root, repository, command, adopt, records, failures}:
  ExecutionOptions & {records: ControlRecord[]; failures: unknown[]}) {
  assert.deepEqual(records.map(record => record.mode), packedEffectControlCases);
  for (const record of records) {
    record.status = 'running'; record.phases = []; delete record.unexecutedReason;
    try {
      await runControl({prepared, root, repository, command, adopt, record});
      record.completed = true; record.status = 'passed';
    } catch (error) {
      record.status = 'failed'; record.error = nodeBenchmarkFailure(error); failures.push(error);
    }
  }
}
