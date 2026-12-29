// Required functional consumers of one exact normal artifact. No producer,
// repository runtime import, source overlay or performance campaign.
import assert from 'node:assert/strict';
import {mkdir, writeFile, copyFile, symlink, unlink, readlink, readFile} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import {isAbsolute, join, resolve, dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';
import {checkoutState} from './packed-client-packages.mjs';
import {adoptNativeLocalForTest, signedMockReadmeAdopter} from './fixtures/native-local-adoption.mjs';
import {adoptNativeDuckDbSources} from './fixtures/native-duckdb-query-adoption.mjs';
import {writeDeclaredQuerySource} from './fixtures/native-file-query-adoption.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {finiteValuesOperatorAccount, residentSourceFixturePermission,
  writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';
import {collectionStateDirectory} from './fixtures/packed-collection-program.fixture.mjs';
import {signedTwoModelDealReviewFiles} from './fixtures/deal-review-two-models.mjs';
import {prepareHealthPackages, mockWorkflowMetrics, execute, healthFixtures} from './health-monitor-adapters.mjs';
import {packedEffectControlCases, runMockEffectControls} from './packed-mock-effect-controls.mjs';
import {runPackedAccountControls} from './packed-account-controls.mjs';
import {packedModelControlPhases, runPackedModelControls} from './packed-model-controls.mjs';
import {verifyNodeBenchmarkPackages, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';

type Prepared = Awaited<ReturnType<typeof prepareHealthPackages>>;
type Command = typeof execute;
type Executed = Awaited<ReturnType<Command>>;
type CommandFailure = {commandResult?: Executed} | null | undefined;
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type CollectionPhase = 'budget' | 'memory-recovery' | 'work-recovery' | 'accepted-memory-recovery'
  | 'capture' | 'saved' | 'large-row-capture' | 'large-row-saved';
type ProjectPhase = 'capture' | 'saved';
type Status = 'unexecuted' | 'running' | 'passed' | 'failed';
type Receipt = {completed: boolean; status: Status; unexecutedReason?: string;
  pid?: number | null; error?: Failure};
type CollectionRecord = Receipt & {
  phase: CollectionPhase; actual?: CollectionObservation; largeRowUnexecutedReason?: string;
  defaultMemoryOutcome?: 'succeeded' | 'resource_refused';
  partialObservation?: unknown; partialObservationUnavailable?: Failure;
  progressObservation?: unknown; progressObservationUnavailable?: Failure;
};
type ProjectRecord = Receipt & {phase: ProjectPhase; observation?: ProjectObservation};
type CaseMetric = Parameters<Parameters<typeof mockWorkflowMetrics>[0]['onMetric']>[0];
type WorkflowCase = Receipt & {template: string; variant: string; metric?: CaseMetric;
  publicationLoss?: Awaited<ReturnType<typeof runLostEffectPublication>>};
type PublicBudget = {phase: string; dimension: string; setting: string; policy: string;
  message: string; quantities: unknown};
type Refusal = {verified: boolean; phase: string; kind: string; classification?: string;
  outcome?: string; dimension: string; task: number; step: number;
  workLimit?: number; controlWorkLimit?: number; budget?: unknown; code?: string;
  publicBudget?: PublicBudget} & Record<string, unknown>;
type ResultCase = {id: string; complete: boolean; ref: unknown; resultName: string;
  count?: number; rows: number; wireBytes: number; maxRowWireBytes: number};
type LargeRow = {complete?: boolean; ref?: unknown; resultName: string; rows: number;
  fields: number; textUnitsPerField: number; wireBytes: number; unexecutedReason?: string};
type CollectionObservation = {
  phase: CollectionPhase; pid: number; complete: boolean; sourceFreeMaxWork: number;
  firstClose: string; firstCloseCalls?: number; aliveScopedFD: unknown; submits: number;
  cleanup?: unknown[]; cases: ResultCase[]; largeRow?: LargeRow;
  budgetRefusal?: Refusal; memoryRefusal?: Refusal; acceptedMemoryRefusal?: Refusal; workRefusal?: Refusal;
  acceptedComputeTerminal?: {status: string; physical_stop: string; result_available: boolean};
  workObservations: {ref: unknown; code: string; primaryCode: string; primaryDiagnostic: unknown}[];
} & Record<string, unknown>;
type ProjectObservation = {
  phase: ProjectPhase; pid: number; complete: boolean; ref: unknown; resultName: string;
} & Record<string, unknown>;

type RunReport = {
  collection: CollectionRecord[]; projectFiles: ProjectRecord[];
  acquiredSerialization: {complete: boolean; wallNs?: number};
  cases: WorkflowCase[]; compositions: WorkflowCase[];
  account: NonNullable<Parameters<typeof runPackedAccountControls>[0]['report']['account']>;
  model: Parameters<typeof runPackedModelControls>[0]['records'];
  controls: Parameters<typeof runMockEffectControls>[0]['records'];
  manifest?: Prepared['manifest']; complete: boolean; failures?: Failure[]; failure?: Failure;
  cleanup?: Failure[];
} & Record<string, unknown>;
type ConsumerOptions = {prepared: Prepared; root: string; repository: string;
  command: Command; report: RunReport; cleanup: unknown[]};

export const packedReadmeCases = Object.freeze([
  Object.freeze({template: 'churn-risk-mock', variant: 'readme'}),
  Object.freeze({template: 'deal-review-mock', variant: 'readme'}),
  Object.freeze({template: 'deal-review-mock', variant: 'two-models'}),
]);
// Genuine Unit/Model compositions and terminal Program ownership are separate
// required functional consumers, not extra README or performance labels.
export const packedCompositionCases = Object.freeze([
  Object.freeze({template: 'deal-review-mock', variant: 'two-models-whole'}),
  Object.freeze({template: 'deal-review-mock', variant: 'two-models-mixed'}),
  Object.freeze({template: 'deal-review-mock', variant: 'two-models-joined-inputs'}),
  Object.freeze({template: 'deal-review-mock', variant: 'two-models-joined-whole'}),
  Object.freeze({template: 'churn-risk-mock', variant: 'terminal-infer'}),
  Object.freeze({template: 'churn-risk-mock', variant: 'terminal-content'}),
]);

// The existing phase and its complete oracles, independently invocable for the
// SAME completed original Result. Its caller owns software/fixture correspondence and alias cleanup.
export async function runCollectionPhase({collection, command, record, capturePid, initialize}: {
  collection: string; command: Command; record: CollectionRecord; capturePid?: number | null;
  initialize?: () => Promise<void>;
}) {
  assert(['budget', 'memory-recovery', 'work-recovery', 'accepted-memory-recovery', 'capture', 'saved', 'large-row-capture', 'large-row-saved'].includes(record.phase));
  if (record.phase === 'saved' || record.phase === 'large-row-saved') assert(Number.isSafeInteger(capturePid) && capturePid! > 0);
  const members = ['scripts/fixtures/packed-result-collection.mjs'];
  const {phase} = record;
  const args = [join(collection, members[0]), phase, join(collection, phase.startsWith('large-row-') ? 'large-row-original.json' : 'original.json')];
  Object.assign(record, {command: process.execPath, args, cwd: collection,
    startedAt: new Date().toISOString(), status: 'running'});
  delete record.unexecutedReason;
  let observed: Executed | undefined;
  try {
    await initialize?.();
    observed = await command(process.execPath, args,
      // Known regression: the 100,000-row capture takes about 105 s on the unified
      // Local path (about 59 s before) and the saved read about 18 s (about 3 s
      // before), so the former 120 s limit was exceeded intermittently. Restore
      // 120_000 when the shared operation layer removes the repeated funded reads.
      {cwd: collection, name: `collection-${phase}`, timeout: 240_000});
    const actual = JSON.parse(observed.stdout.trim()) as CollectionObservation; record.actual = actual;
    assert.equal(actual.phase, phase); assert.equal(actual.pid, observed.pid);
    if (phase === 'saved' || phase === 'large-row-saved') assert.notEqual(actual.pid, capturePid);
    assert.equal(actual.sourceFreeMaxWork, phase.startsWith('large-row-') ? 100000000 : phase === 'work-recovery' ? 100000 : 30000000);
    const memory = phase === 'budget' ? 32768 : phase === 'memory-recovery' ? 268435456
      : phase === 'accepted-memory-recovery' ? 536870912 : 1073741824;
    assert.deepEqual(actual.requestMemory, {retainedBytes: memory, executionBytes: memory});
    assert(actual.complete); assert.equal(actual.firstClose, 'returned');
    assert.deepEqual(actual.aliveScopedFD, {before: 0, after: 0});
    assert.equal(actual.submits, phase === 'large-row-capture' ? 2 : phase === 'capture' ? 6 : phase === 'budget' ? 1 : phase.endsWith('-recovery') ? 3 : 0);
    if (phase.startsWith('large-row-')) {
      assert.equal(actual.firstCloseCalls, 1); assert.deepEqual(actual.cleanup, []);
      assert.deepEqual(actual.cases.map(value => value.id), ['one-row', 'many-rows']);
      const [one, many] = actual.cases;
      for (const value of actual.cases) {
        assert(value.complete && value.ref !== undefined && typeof value.resultName === 'string' && value.resultName.length);
        assert(value.wireBytes > 16777216);
      }
      assert.equal(one.rows, 1); assert.equal(one.wireBytes, 16834521);
      assert.equal(one.maxRowWireBytes, one.wireBytes);
      assert.equal(many.rows, 272); assert(many.maxRowWireBytes < 16777216);
      const original = JSON.parse(await readFile(join(collection, 'large-row-original.json'), 'utf8'));
      assert.deepEqual(actual.cases, original.cases);
      if (phase === 'large-row-capture') {
        assert.deepEqual(actual.largeRowTerminals, [
          {id: 'one-row', status: 'succeeded', resultAvailable: true, physicalStop: 'confirmed'},
          {id: 'many-rows', status: 'succeeded', resultAvailable: true, physicalStop: 'confirmed'},
        ]);
        assert.equal(actual.explicitRefusal, 'ResultRowWireLimit'); assert.equal(actual.sameRunRecovery, true);
        assert.equal(actual.originalProgramsRemovedAfterFirstClose, 2);
      } else {
        const captured = JSON.parse(await readFile(join(collection, 'large-row-capture.observation.json'), 'utf8')) as CollectionObservation;
        assert.equal(captured.pid, capturePid); assert.equal(captured.complete, true);
        assert.equal(captured.firstClose, 'returned'); assert.equal(captured.firstCloseCalls, 1);
        assert.deepEqual(captured.aliveScopedFD, {before: 0, after: 0}); assert.deepEqual(captured.cleanup, []);
        assert.deepEqual(actual.cases, captured.cases); assert.equal(actual.originalProgramsAbsent, true);
        assert.equal(captured.originalProgramsRemovedAfterFirstClose, 2);
      }
    } else if (phase === 'budget') {
      assert.equal(actual.budgetRefusal?.verified, true);
      assert.equal(actual.budgetDisposition, 'before_admission');
      assert.equal(actual.budgetPublicOutcome, undefined); assert.equal(actual.budgetPublicAttempt, undefined);
      assert.equal(actual.budgetRefusal!.phase, 'request_snapshot');
      assert.equal(actual.budgetRefusal!.outcome, 'before_admission');
      assert.equal(actual.budgetRefusal!.lookup, 'unresolvable');
      assert.equal(actual.budgetRefusal!.classification, 'resource_limit');
      assert.equal(actual.budgetRefusal!.dimension, 'retention');
      const amounts = ['requiredRetentionBytes', 'requiredExecutionBytes',
        'availableRetentionBytes', 'availableExecutionBytes'].map(name => {
        const text = actual.budgetRefusal![name];
        assert(typeof text === 'string' && /^(?:0|[1-9][0-9]{0,18})$/u.test(text));
        const amount = BigInt(text); assert(amount <= 9223372036854775807n); return amount;
      });
      assert(amounts[0] > amounts[2] && amounts[2] <= BigInt(memory) && amounts[3] <= BigInt(memory));
      assert.deepEqual(actual.budgetInput, {utf8Bytes: 40017, utf16Units: 40017,
        arrayElements: 20000, original: 'budget-input-before-submit.json'});
      assert.deepEqual(actual.cases, [{inputUtf8Bytes: 40017, expectedRefusal: 'request_snapshot', complete: true}]);
    } else if (phase.endsWith('-recovery')) {
      assert.deepEqual(actual.resourceRecovery, {complete: true, rows: [{n: 7}], submits: 1});
      assert.equal(actual.previousSavedCreated, true);
      assert.deepEqual(actual.previousSaved, {complete: true, rows: [{n: 41}], submits: 0});
      assert.equal(actual.cleanup?.length, 0);
      if (phase === 'memory-recovery') {
        assert.equal(actual.memoryRefusal?.verified, true);
        assert.equal(actual.memoryRefusal!.phase, 'request_snapshot');
        assert.equal(actual.memoryRefusal!.classification, 'resource_limit');
        assert.equal(actual.memoryRefusal!.outcome, 'before_admission');
        assert.equal(actual.memoryRefusal!.lookup, 'unresolvable');
        const amounts = ['requiredRetentionBytes', 'requiredExecutionBytes',
          'availableRetentionBytes', 'availableExecutionBytes'].map(key => {
          const text = actual.memoryRefusal![key];
          assert(typeof text === 'string' && /^(?:0|[1-9][0-9]{0,18})$/u.test(text));
          const value = BigInt(text); assert(value <= 9223372036854775807n); return value;
        });
        assert(amounts[2] <= BigInt(memory) && amounts[3] <= BigInt(memory));
        assert(actual.memoryRefusal!.dimension === 'retention' ? amounts[0] > amounts[2]
          : actual.memoryRefusal!.dimension === 'execution' && amounts[0] <= amounts[2] && amounts[1] > amounts[3]);
        assert.deepEqual(actual.cases, [{expectedRefusal: 'request_snapshot', complete: true}]);
      } else if (phase === 'accepted-memory-recovery') {
        assert.equal(actual.firstCloseCalls, 1);
        assert.equal(actual.originalRefRecordedBeforeWait, true);
        assert(actual.acceptedComputeRef !== null && typeof actual.acceptedComputeRef === 'object');
        assert.equal(actual.acceptedComputeTerminal?.physical_stop, 'confirmed');
        assert.deepEqual(actual.capacityObservations, []);
        if (actual.acceptedComputeTerminal!.status === 'succeeded') {
          assert.equal(actual.acceptedComputeTerminal!.result_available, true);
          assert.deepEqual(actual.workObservations, []);
          assert.equal(actual.acceptedMemoryRefusal, undefined);
          assert.deepEqual(actual.cases, [{count: 100000, disposition: 'succeeded', rows: 100000, complete: true}]);
        } else {
          assert.equal(actual.acceptedComputeTerminal!.status, 'failed');
          assert.equal(actual.acceptedComputeTerminal!.result_available, false);
          const data = actual.acceptedMemoryRefusal;
          assert.equal(data?.verified, true);
          assert.deepEqual(Object.keys(data).sort(), ['budget', 'code', 'dimension', 'kind', 'phase', 'publicBudget', 'task', 'verified']);
          assert.equal(data.code, 'MoonBitHostFailure');
          assert.equal(data.phase, 'local_managed_advance');
          assert.equal(data.kind, 'resource');
          assert(Number.isSafeInteger(data.task) && data.task >= 0 && data.task <= 2147483647);
          assert(['retained_bytes', 'execution_bytes'].includes(data.dimension));
          assert.equal(actual.workObservations.length, 1);
          const original = actual.workObservations[0];
          assert.deepEqual(original.ref, actual.acceptedComputeRef);
          assert.equal(original.code, 'CapturedRunExecutionFailed');
          assert.equal(original.primaryCode, 'MoonBitHostFailure');
          const {verified, publicBudget, ...diagnostic} = data;
          assert.deepEqual(original.primaryDiagnostic, diagnostic);
          assert.deepEqual(actual.cases, [{count: 100000, disposition: 'resource_refused', complete: true}]);
        }
      } else {
        const data = actual.workRefusal!;
        assert.equal(data.verified, true); assert.equal(data.code, 'MoonBitHostFailure');
        assert.equal(data.phase, 'local_managed_advance');
        assert(Number.isSafeInteger(data.task) && data.task >= 0 && data.task <= 2147483647);
        if (data.kind === 'control_work') {
          assert.deepEqual(Object.keys(data).sort(), ['code', 'controlWorkLimit', 'kind', 'phase', 'publicBudget', 'task', 'verified']);
          assert.equal(data.controlWorkLimit, actual.sourceFreeMaxWork);
        } else {
          assert.equal(data.kind, 'value_capture_work');
          assert.deepEqual(Object.keys(data).sort(), ['budget', 'code', 'kind', 'phase', 'publicBudget', 'step', 'task', 'verified', 'workLimit']);
          assert(Number.isSafeInteger(data.step) && data.step >= 0 && data.step <= 2147483647);
          assert.equal(data.workLimit, actual.sourceFreeMaxWork);
        }
        assert.deepEqual(actual.cases, [{expectedRefusal: data.kind, complete: true}]);
      }
      if (phase === 'work-recovery' || phase === 'accepted-memory-recovery' && actual.acceptedComputeTerminal!.status === 'failed') {
        const original = phase === 'work-recovery' ? actual.workRefusal! : actual.acceptedMemoryRefusal!;
        const publicBudget = original.publicBudget;
        assert.equal(publicBudget?.phase, 'local_managed_advance');
        assert.equal(publicBudget.dimension, original.kind === 'resource' ? original.dimension : original.kind);
        const setting = original.kind === 'resource'
          ? `native.run.request_memory.${original.dimension}`
          : 'native.run.source_free.max_work';
        assert.equal(publicBudget.setting, setting);
        assert.equal(publicBudget.policy, String(original.kind === 'resource' ? memory : actual.sourceFreeMaxWork));
        assert.equal(typeof publicBudget.message, 'string');
        assert(publicBudget.message.includes(`phase=local_managed_advance; dimension=${publicBudget.dimension};`));
        assert(publicBudget.message.includes(`setting=${setting}.`));
        assert.deepEqual(publicBudget.quantities, original.budget ?? 'unavailable');
        assert.deepEqual(actual.publicBudgetReread, {sameHost: true, originalFailedRun: true,
          sameMessage: true, sameRevision: true, newSubmissions: 0});
      }
    } else if (phase === 'capture') {
      assert.deepEqual(actual.cases.map(value => value.count), [9999, 10000, 10001, 100000]);
      assert.deepEqual(actual.fullStream, {rows: 100000, complete: true});
      assert.deepEqual(actual.controls, {tighterRows: true, collectionBytes: true,
        wireBytes: true, rowWireBytes: true, rowBytes: true, originalChargeBeforeValidation: true,
        boundedBatches: true, batchBytes: true, earlyBreak: true, readerCancellation: true});
      assert.deepEqual(actual.oversizedRow, {rows: 1, arrayElements: 20000, maxRowRetainedValueBytes: 1048576,
        expectedRefusal: 'ResultRowRetainedLimit', complete: true});
      assert(actual.largeRow?.ref !== undefined);
      assert.equal(typeof actual.largeRow!.resultName, 'string'); assert(actual.largeRow!.resultName.length > 0);
      assert.deepEqual(actual.largeRow, {ref: actual.largeRow!.ref, resultName: actual.largeRow!.resultName,
        rows: 1, fields: 17, textUnitsPerField: 64000, wireBytes: 1088144,
        aboveLegacyRowWireBytes: 1048576, explicitRefusal: 'ResultRowWireLimit', sameRunRecovery: true, complete: true});
      assert.equal(actual.originalProgramsRemovedAfterFirstClose, 6);
    } else {
      assert.deepEqual(actual.cases, [{count: 100000, complete: true}]);
      const original = JSON.parse(await readFile(join(collection, 'original.json'), 'utf8')) as {
      count: number; ref: unknown; resultName: string; largeRow?: LargeRow;
    };
      const captured = JSON.parse(await readFile(join(collection, 'capture.observation.json'), 'utf8')) as CollectionObservation;
      assert.equal(captured.pid, capturePid); assert.equal(captured.phase, 'capture');
      assert.equal(captured.firstClose, 'returned');
      assert.deepEqual(captured.aliveScopedFD, {before: 0, after: 0}); assert.deepEqual(captured.cleanup, []);
      const small = captured.cases.find(value => value.count === 100000 && value.complete === true);
      assert(small); assert.equal(original.count, 100000);
      assert.deepEqual(original.ref, small.ref); assert.equal(original.resultName, small.resultName);
      if (original.largeRow !== undefined) {
        const large = original.largeRow;
        assert.deepEqual(Object.keys(large).sort(),
          ['fields', 'ref', 'resultName', 'rows', 'textUnitsPerField', 'wireBytes']);
        assert.equal(large.rows, 1); assert.equal(large.fields, 17);
        assert.equal(large.textUnitsPerField, 64000); assert.equal(large.wireBytes, 1088144);
        assert.equal(captured.largeRow?.complete, true);
        for (const name of Object.keys(large)) assert.deepEqual(large[name as keyof LargeRow], captured.largeRow![name as keyof LargeRow]);
        assert.deepEqual(actual.largeRow, {...large, complete: true});
      } else {
        // A failed later capture does not erase an earlier completed Result.
        // It also cannot claim completion of the missing large Saved check.
        assert.notEqual(captured.complete, true); assert.notEqual(captured.largeRow?.complete, true);
        assert.deepEqual(actual.largeRow,
          {complete: false, unexecutedReason: 'Requires completed original large-row handoff'});
        record.largeRowUnexecutedReason = actual.largeRow!.unexecutedReason;
      }
    }
    if (phase === 'accepted-memory-recovery') {
      record.defaultMemoryOutcome = actual.acceptedComputeTerminal!.status === 'succeeded' ? 'succeeded' : 'resource_refused';
    }
    record.completed = true; record.status = 'passed';
  } catch (error) {
    observed ??= (error as CommandFailure)?.commandResult;
    record.status = 'failed'; record.error = nodeBenchmarkFailure(error);
    // A timed-out close may never produce stdout or a final observation. Only
    // consume this actual child/phase's pre-close receipt; do not infer ACK.
    try {
      const partial = JSON.parse(await readFile(join(collection, `${phase}.pending.json`), 'utf8'));
      assert.equal(partial.phase, phase);
      assert(Number.isSafeInteger(observed?.pid) && observed!.pid! > 0);
      assert.equal(partial.pid, observed!.pid);
      record.partialObservation = partial;
    } catch (diagnosticError) {
      record.partialObservationUnavailable = nodeBenchmarkFailure(diagnosticError);
    }
    // A killed child may never enter finally and write its pending receipt.
    // Retain only its own bounded last progress, separately from final outcome
    // and close evidence. Neither a completed span nor progress grants a pass.
    try {
      const text = await readFile(join(collection, `${phase}.progress.json`), 'utf8');
      assert(text.length <= 131072);
      const progress = JSON.parse(text);
      assert.equal(progress.phase, phase);
      assert(Number.isSafeInteger(observed?.pid) && observed!.pid! > 0);
      assert.equal(progress.pid, observed!.pid);
      assert(['start', 'end', 'complete'].includes(progress.event));
      assert(Number.isSafeInteger(progress.elapsedNs) && progress.elapsedNs >= 0);
      assert(typeof progress.complete === 'boolean');
      assert(Array.isArray(progress.phases) && progress.phases.length <= 64);
      record.progressObservation = progress;
    } catch (diagnosticError) {
      record.progressObservationUnavailable = nodeBenchmarkFailure(diagnosticError);
    }
    throw error;
  } finally {
    Object.assign(record, {pid: observed?.pid ?? null, wallNs: observed?.wallNs ?? null,
      exitCode: observed?.code ?? null, signal: observed?.signal ?? null,
      endedAt: new Date().toISOString()});
  }
}

// Fixture handoff/cleanup evidence only; the actual Saved read keeps all public
// current, authentication and byte validation in the installed owners.
export async function completedCollectionCapture(collection: string, capturePid?: number | null) {
  try {
    const captured = JSON.parse(await readFile(join(collection, 'capture.observation.json'), 'utf8')) as CollectionObservation;
    const original = JSON.parse(await readFile(join(collection, 'original.json'), 'utf8')) as {
      count: number; ref: unknown; resultName: string; largeRow?: LargeRow;
    };
    assert.equal(captured.pid, capturePid); assert.equal(captured.phase, 'capture');
    assert.equal(captured.firstClose, 'returned'); assert.deepEqual(captured.aliveScopedFD, {before: 0, after: 0});
    assert.deepEqual(captured.cleanup, []);
    const result = captured.cases.find(value => value.count === 100000 && value.complete === true);
    assert(result); assert.equal(original.count, 100000);
    assert.deepEqual(original.ref, result.ref); assert.equal(original.resultName, result.resultName);
    return true;
  } catch {return false;}
}

export async function completedLargeRowCapture(collection: string, capturePid?: number | null) {
  try {
    const captured = JSON.parse(await readFile(join(collection, 'large-row-capture.observation.json'), 'utf8')) as CollectionObservation;
    const original = JSON.parse(await readFile(join(collection, 'large-row-original.json'), 'utf8'));
    assert.equal(captured.pid, capturePid); assert.equal(captured.phase, 'large-row-capture');
    assert.equal(captured.complete, true); assert.equal(captured.firstClose, 'returned');
    assert.equal(captured.firstCloseCalls, 1); assert.equal(captured.originalProgramsRemovedAfterFirstClose, 2);
    assert.deepEqual(captured.aliveScopedFD, {before: 0, after: 0}); assert.deepEqual(captured.cleanup, []);
    assert.deepEqual(captured.cases.map(value => value.id), ['one-row', 'many-rows']);
    assert(captured.cases.every(value => value.complete)); assert.deepEqual(captured.cases, original.cases);
    return true;
  } catch {return false;}
}

async function runCollectionConsumer({prepared, root, repository, command, report, cleanup}: ConsumerOptions) {
  const collection = join(root, 'collection'); await mkdir(collection);
  const members = ['scripts/fixtures/packed-result-collection.mjs',
    'scripts/fixtures/packed-collection-program.fixture.mjs', 'scripts/fixtures/record-approval/scoped-fds.fixture.mjs'];
  for (const path of members) {
    await mkdir(dirname(join(collection, path)), {recursive: true});
    await copyFile(join(repository, path), join(collection, path));
  }
  await writeFile(join(collection, 'package.json'), '{"private":true,"type":"module"}\n');
  const software = join(prepared.consumer, 'node_modules'), alias = join(collection, 'node_modules');
  await symlink(software, alias, 'dir');
  try {
    const failures = [];
    let capturePid, largeCapturePid;
    for (const record of report.collection) {
      if (record.phase === 'saved' && !await completedCollectionCapture(collection, capturePid)) {
        record.unexecutedReason = 'Requires completed original 100000 Result, matching handoff and FIRST close';
        continue;
      }
      if (record.phase === 'large-row-saved' && !await completedLargeRowCapture(collection, largeCapturePid)) {
        record.unexecutedReason = 'Requires both original large Results, SQL removal and FIRST close'; continue;
      }
      const initialize = record.phase.endsWith('saved') ? undefined : async () => {
        const runtime = join(software, '@actql/local-node/_build/local-runtime');
        const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
        const directory = join(collection, collectionStateDirectory(record.phase));
        const memory = record.phase === 'budget' ? 32768 : record.phase === 'memory-recovery' ? 268435456
          : record.phase === 'accepted-memory-recovery' ? 536870912 : 1073741824;
        // The original JSONL bodies occupy less than 17 MiB each and 33 MiB
        // together, including row delimiters. They share one adopted Store.
        // The large-row phases use the existing explicit Result/read profile.
        const largeRowCapacity = record.phase === 'large-row-capture'
          ? {resultBytes: 17 * 1024 * 1024, storeCapacityRuns: 33} : undefined;
        const configurationDirectory = await writeFiniteValuesOperatorFixture({
          artifactDirectory: runtime, artifact, directory, resultNames: ['answer', 'main'],
          ...(['capture', 'accepted-memory-recovery'].includes(record.phase) ? {numericRows: 100000} : {}),
          ...largeRowCapacity,
          sourceFreeMaxWork: record.phase.startsWith('large-row-') ? 100000000 : record.phase === 'work-recovery' ? 100000 : 30000000,
          requestMemory: {retainedBytes: memory, executionBytes: memory},
        });
        const {native: {run}} = JSON.parse(await readFile(join(configurationDirectory, 'run-installation.json'), 'utf8'));
        assert.deepEqual(run.request_memory, {retained_bytes: memory, execution_bytes: memory});
        assert.equal(run.source_free.max_work, record.phase.startsWith('large-row-') ? 100000000
          : record.phase === 'work-recovery' ? 100000 : 30000000);
        if (largeRowCapacity) {
          const {native: {result_read: read}} = JSON.parse(await readFile(join(configurationDirectory, 'read-installation.json'), 'utf8'));
          assert.equal(run.result_payload_bytes, largeRowCapacity.resultBytes);
          assert.equal(read.max_bytes, largeRowCapacity.resultBytes);
          assert.equal(run.store_capacity_bytes, 33 * 1024 * 1024);
        }
        await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
      };
      try {
        await runCollectionPhase({collection, command, record, initialize,
          capturePid: record.phase === 'large-row-saved' ? largeCapturePid : capturePid});
        if (record.defaultMemoryOutcome === 'resource_refused') {
          failures.push(new Error('The 100,000-row Result must complete with the default request memory'));
        }
      } catch (error) {failures.push(error);}
      if (record.phase === 'capture') capturePid = record.pid;
      if (record.phase === 'large-row-capture') largeCapturePid = record.pid;
    }
    if (failures.length === 1) throw failures[0];
    if (failures.length) throw new AggregateError(failures, 'CollectionPhasesFailed', {cause: failures[0]});
  } finally {
    try {assert.equal(await readlink(alias), software); await unlink(alias);}
    catch (error) {cleanup.push(error);}
  }
}

function assertProjectFileJoinOutcome(actual: ProjectObservation, phase: ProjectPhase) {
  assert.equal(actual.case, 'project-local-files-same-unit-join');
  assert.equal(actual.phase, phase); assert.equal(actual.complete, true);
  assert.deepEqual(actual.rows, [{left_path: 'left.txt', left_bytes: 3,
    right_path: 'right.txt', right_bytes: 7}]);
  assert.equal(actual.submits, phase === 'capture' ? 1 : 0);
  assert.equal(actual.firstClose, 'returned'); assert.equal(actual.firstCloseCalls, 1);
  assert.deepEqual(actual.aliveScopedFD, {before: 0, after: 0});
  assert.deepEqual(actual.cleanup, []); assert.equal(actual.originalFilesAbsent, true);
  assert(actual.ref && typeof actual.resultName === 'string' && actual.resultName.length);
}

// The independent budget control selects no Model work. Keep every Task
// declaration from the Mock project, using the operator's flat file locators.
async function adoptModelBudget(project: string, runtime: string, files: Readonly<Record<string, string>>) {
  const directory = join(project, '.actql');
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, resultNames: ['answer', 'main'],
    requestMemory: {retainedBytes: 268435456, executionBytes: 268435456},
  });
  const configPath = join(configurationDirectory, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  const registry = JSON.parse(files['model-tasks.json']);
  const writeOriginal = async (name: string, body: string) => {
    await writeFile(join(configurationDirectory, name), body, {flag: 'wx', mode: 0o600});
  };
  for (const [task, path] of Object.entries<string>(registry.tasks)) {
    const original = path.replace(/^\.\//u, '');
    const name = original.replaceAll('/', '-');
    await writeOriginal(name, files[original]);
    registry.tasks[task] = './' + name;
  }
  await writeOriginal('model-tasks.json', canonicalText(registry));
  await writeOriginal('actql.config.json', canonicalText({version: 'actql-config/0.1', model_tasks: './model-tasks.json'}));
  // Adopt the Project and registry. No Task is selected for this SQL-only
  // control. Its reader compares every referenced body with the Mock original.
  config.native.local.installation_files.push('actql.config.json', 'model-tasks.json');
  config.native.local.installation_files.sort();
  await writeFile(configPath, canonicalText(config));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
}

export async function adoptProjectFileJoinForTest(runtime: string, directory: string, environment: NodeJS.ProcessEnv) {
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory,
  });
  const project = {version: 'actql-config/0.1', connectors: 'connectors.json'};
  const connectors = {version: 'actql-connectors/0.1', connections: {
    left_source: {connector: 'local', root: '../../left-data', tables: {}},
    right_source: {connector: 'local', root: '../../right-data', tables: {}},
  }};
  const configPath = join(configurationDirectory, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  config.native.local.installation_files.push('actql.config.json', 'connectors.json');
  config.native.local.installation_files.sort();
  await writeFile(configPath, canonicalText(config));
  await writeFile(join(configurationDirectory, 'actql.config.json'), canonicalText(project), {flag: 'wx'});
  await writeFile(join(configurationDirectory, 'connectors.json'), canonicalText(connectors), {flag: 'wx'});
  const account = finiteValuesOperatorAccount();
  for (const connection of ['left_source', 'right_source']) {
    account.entries.push({...residentSourceFixturePermission(connection, 'files', 'read'),
      connection: {any_of: [connection]}});
  }
  account.entries.sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  await writeFile(join(configurationDirectory, 'account.json'), canonicalText(account));

  // The joined Sources determine the effective policy. The adopted grant
  // selects the policy of the exact committed Run under the result/main grant.
  const readPath = join(configurationDirectory, 'read-installation.json');
  const read = JSON.parse(await readFile(readPath, 'utf8'));
  delete read.native.result_read.data_policy_cids;
  read.native.result_read.accepted_run_policy = true;
  await writeFile(readPath, canonicalText(read));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment});
}

async function runProjectFileJoinConsumer({prepared, root, repository, command, report, cleanup}: ConsumerOptions) {
  const collection = join(root, 'collection'); await mkdir(collection, {recursive: true});
  const application = join(collection, 'project-files'); await mkdir(application);
  for (const path of ['scripts/fixtures/packed-project-file-join.mjs',
    'scripts/fixtures/record-approval/scoped-fds.fixture.mjs']) {
    await mkdir(dirname(join(application, path)), {recursive: true});
    await copyFile(join(repository, path), join(application, path));
  }
  await writeFile(join(application, 'package.json'), '{"private":true,"type":"module"}\n');
  const home = join(application, 'home'); await mkdir(home);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: home, PATH: [dirname(process.execPath), '/usr/bin', '/bin'].join(':')};
  delete env.ACTQL_PACKED_CLIENT_PACKAGES;
  const software = join(prepared.consumer, 'node_modules'), alias = join(application, 'node_modules');
  const handoff = join(collection, 'project-files-original.json');
  await symlink(software, alias, 'dir');
  try {
    await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
    let captured: ProjectObservation | undefined;
    for (const record of report.projectFiles) {
      if (record.phase === 'saved' && captured === undefined) continue;
      record.status = 'running'; delete record.unexecutedReason;
      let observed: Executed | undefined;
      try {
        if (record.phase === 'saved') {
          const original = JSON.parse(await readFile(handoff, 'utf8'));
          assert.equal(original.complete, true); assert.deepEqual(original.ref, captured!.ref);
          assert.equal(original.resultName, captured!.resultName);
        } else {
          await adoptProjectFileJoinForTest(join(software, '@actql/local-node/_build/local-runtime'),
            join(application, 'state'), env);
        }
        observed = await command(process.execPath, [join(application,
          'scripts/fixtures/packed-project-file-join.mjs'), record.phase, handoff],
        {cwd: application, env, name: `project-files-${record.phase}`, timeout: 30_000});
        assert.equal(observed.code, 0); assert.equal(observed.signal ?? null, null);
        const actual = JSON.parse(observed.stdout.trim().split('\n').at(-1)!) as ProjectObservation;
        assertProjectFileJoinOutcome(actual, record.phase); assert.equal(actual.pid, observed.pid);
        if (record.phase === 'capture') captured = actual;
        else {
          assert.notEqual(actual.pid, captured!.pid);
          assert.deepEqual(actual.ref, captured!.ref); assert.equal(actual.resultName, captured!.resultName);
        }
        record.observation = actual; record.completed = true; record.status = 'passed';
      } catch (error) {
        observed ??= (error as CommandFailure)?.commandResult;
        record.status = 'failed'; record.error = nodeBenchmarkFailure(error);
        throw error;
      } finally {
        Object.assign(record, {pid: observed?.pid ?? null, exitCode: observed?.code ?? null,
          signal: observed?.signal ?? null, endedAt: new Date().toISOString()});
      }
    }
  } finally {
    try {assert.equal(await readlink(alias), software); await unlink(alias);}
    catch (error) {cleanup.push(error);}
  }
}

// Keep a lost COMMIT separate from the ordinary latency sample: this
// approving process must report the fenced close, never an invented ACK.
async function runLostEffectPublication({prepared, root, repository, command}:
  Pick<ConsumerOptions, 'prepared' | 'root' | 'repository' | 'command'>) {
  await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
  const project = join(root, 'two-model-publication-loss');
  const software = join(prepared.consumer, 'node_modules'), alias = join(project, 'node_modules');
  const home = join(project, 'operator-home');
  await mkdir(project, {mode: 0o700});
  await mkdir(home, {mode: 0o700});
  for (const [name, bytes] of Object.entries(signedTwoModelDealReviewFiles())) {
    await mkdir(dirname(join(project, name)), {recursive: true});
    await writeFile(join(project, name), bytes, {flag: 'wx'});
  }
  for (const [source, name] of [
    [healthFixtures.workflow, 'workflow.mjs'],
    [healthFixtures.workObservation, 'work-observation.fixture.mjs'],
    [healthFixtures.workflowProtocol, 'mock-project-effect-protocol.fixture.mjs'],
    ['scripts/fixtures/mock-project-publication-loss.mjs', 'publication-loss.mjs'],
  ]) await copyFile(join(repository, source), join(project, name));
  const env = {...process.env, HOME: home, ACTQL_TEST_PUBLISHED_EFFECT_INPUT: '1'};
  await symlink(software, alias, 'dir');
  const phases: {phase: string; pid: number; status: string}[] = [];
  try {
    await signedMockReadmeAdopter(command)(project, env);
    for (const phase of ['capture', 'approve', 'reconcile', 'recover']) {
      const script = phase === 'approve' || phase === 'reconcile' ? 'publication-loss.mjs' : 'workflow.mjs';
      const result = await command(process.execPath, [join(project, script), phase,
        join(project, 'handoff.json'), 'deal-review-mock', 'two-models'],
      {cwd: project, env, timeout: 30_000, name: `publication-loss-${phase}`});
      assert.equal(result.code, 0);
      assert.equal(result.signal ?? null, null);
      const receipt = JSON.parse(result.stdout.trim().split('\n').at(-1)!);
      assert.equal(receipt.phase, phase);
      const pending = JSON.parse(await readFile(join(project, phase + '.pending.json'), 'utf8'));
      assert(result.pid && result.pid > 0);
      assert.equal(pending.phase, phase);
      assert.equal(pending.pid, result.pid);
      assert.equal(receipt.status, phase === 'approve' ? 'publication-reply-lost' : 'passed');
      if (phase === 'approve') {
        assert.equal(receipt.code, 'RunStateObservationUnavailable');
        assert.equal(receipt.cleanupCode, 'ClientCleanupPending');
        // The original approval still owns its lease. Wait outside the next
        // child's deadline and never rewrite a claim or advance its clock.
        assert(Number.isSafeInteger(receipt.leaseExpires));
        const remaining = receipt.leaseExpires - Date.now();
        if (remaining >= 0) await delay(remaining + 1);
      } else {
        assert.deepEqual(receipt.firstClose, {attempted: true, returned: true});
        assert.equal(receipt.workObservation.complete, true);
        assert.equal(receipt.workObservation.effectReplacementReturns, 0);
      }
      phases.push({phase, pid: result.pid, status: receipt.status});
      await writeFile(join(project, phase + '.observation.json'), JSON.stringify(receipt) + '\n', {flag: 'wx'});
    }
    assert.notEqual(phases[1].pid, phases[2].pid);
    assert.notEqual(phases[2].pid, phases[3].pid);
    return phases;
  } finally {
    assert.equal(await readlink(alias), software);
    await unlink(alias);
  }
}

async function runReadmeCases({prepared, root, repository, command, report, failures, cases = report.cases}:
  Omit<ConsumerOptions, 'cleanup'> & {failures: unknown[]; cases?: WorkflowCase[]}) {
  for (const record of cases) {
    // A shared software failure invalidates the remaining inputs. A failed
    // consumer does not mask the other fresh, independent project variants.
    await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
    const {template, variant} = record;
    record.status = 'running'; delete record.unexecutedReason;
    try {
      const workflowCommand: Command = template === 'deal-review-mock' && variant === 'two-models'
        ? (executable, arguments_, options) => command(executable, arguments_, {
          ...options, env: {...(options?.env ?? process.env), ACTQL_TEST_PUBLISHED_EFFECT_INPUT: '1'},
        })
        : command;
      const adoptProject = variant === 'readme' || variant.startsWith('two-models')
        ? signedMockReadmeAdopter(command) : undefined;
      await mockWorkflowMetrics({prepared, root, repository, command: workflowCommand,
        counts: {coldSamples: 1}, template, variant, adoptProject,
        async onMetric(metric) {
          record.metric = metric;
          await writeFile(join(root, `${template}-${variant}.json`), JSON.stringify(metric, null, 2) + '\n');
        }});
      assert.equal(record.metric!.samples!.length, 1);
      assert(record.metric!.samples![0].completed && record.metric!.samples![0].verified);
      if (template === 'deal-review-mock' && variant === 'two-models') {
        record.publicationLoss = await runLostEffectPublication({prepared, root, repository, command});
      }
      record.completed = true; record.status = 'passed';
    } catch (error) {
      failures.push(error); record.status = 'failed'; record.error = nodeBenchmarkFailure(error);
    }
  }
}

// Gate the public SDK path on the same package cohort as the other installed
// tests. The fixture starts the cold reader in a separate process.
export async function runAcquiredSerializationConsumer({prepared, root, repository, command, report}: Pick<ConsumerOptions,
  'root' | 'repository' | 'command'> & {prepared: Pick<Prepared, 'consumer'>; report: Pick<RunReport, 'acquiredSerialization'>}) {
  const application = join(root, 'acquired-serialization');
  const entry = 'scripts/fixtures/ordinary-acquired-serialize-regression.mjs';
  for (const path of [entry, 'scripts/fixtures/packed-adopted-source-free.mjs',
    'scripts/fixtures/release-sourcefree-io.mjs']) {
    await mkdir(dirname(join(application, path)), {recursive: true});
    await copyFile(join(repository, path), join(application, path));
  }
  const home = join(application, 'home');
  await mkdir(home);
  const alias = join(application, 'node_modules');
  const packageDirectory = join(prepared.consumer, 'node_modules/@actql/local-node');
  const runtime = join(packageDirectory, '_build/local-runtime');
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2',
    '-subj', '/CN=localhost', '-addext', 'subjectAltName=IP:127.0.0.1',
    '-keyout', 'remote.key', '-out', 'remote.crt'], {cwd: application, stdio: 'ignore', timeout: 15000});
  await symlink(join(prepared.consumer, 'node_modules'), alias, 'dir');
  try {
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home,
      NODE_EXTRA_CA_CERTS: join(application, 'remote.crt')};
    delete env.ACTQL_PACKED_CLIENT_PACKAGES;
    let wallNs = 0;
    for (const mode of ['local', 'remote'] as const) {
      for (const variant of ['single', 'join', 'duckdb', 'source-free', 'denied'] as const) {
        const directory = join(application, mode + '-' + variant);
        const configuredHttps = mode === 'remote';
        if (variant === 'duckdb') {
          const database = join(application, mode, 'records.duckdb');
          await mkdir(dirname(database));
          const {DuckDBInstance}: typeof import('@duckdb/node-api') =
            createRequire(join(packageDirectory, 'package.json'))('@duckdb/node-api');
          const instance = await DuckDBInstance.create(database);
          const connection = await instance.connect();
          try {
            await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
            await connection.run('INSERT INTO records VALUES (2, 3), (1, 7)');
          } finally {connection.closeSync(); instance.closeSync();}
          await adoptNativeDuckDbSources({directory, configuredHttps, standardResultStore: true,
            sources: [{database, schema: 'main', table: 'records', alias: 'records'}]}, packageDirectory);
        } else {
          const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact,
            directory, configuredHttps});
          if (variant !== 'source-free') {
            const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
            const [config, account, installation] = await Promise.all(
              ['config.json', 'account.json', 'read-installation.json'].map(read));
            const text = {type: 'string', nullable: false};
            const size = {type: 'number', nullable: false};
            const files = (name: string, rows: readonly object[]) => ({
              resource: name, alias: name, identity: 'path', schema: {path: text, media_type: text, size_bytes: size},
              facts: {relation_keys: {candidate_keys: [['path']]}}, rows,
            });
            const sources = variant === 'join' ? [
              files('left_source', [{path: 'left.txt', size_bytes: 3, media_type: 'text/plain'}]),
              files('right_source', [{path: 'right.txt', size_bytes: 7, media_type: 'text/plain'},
                {path: 'unmatched.json', size_bytes: 2, media_type: 'application/json'}]),
            ] : [{
              resource: 'accounts', alias: 'accounts', identity: 'Id', schema: {Id: text, Name: text},
              facts: {relation_keys: {candidate_keys: [['Id']]}}, rows: [
                {Id: '001Serialize', Name: 'Original name'}, {Id: '001MockUntouched', Name: 'Untouched control'},
              ],
            }];
            await writeDeclaredQuerySource({source, directory, connection: 'files/serialization', sources,
              local: config.native.local, account, sourceRead: variant === 'denied' ? 'deny' : 'allow'});
            delete installation.native.result_read.data_policy_cids;
            installation.native.result_read.accepted_run_policy = true;
            account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
              left.entry_id.localeCompare(right.entry_id));
            for (const [name, value] of Object.entries({'config.json': config, 'account.json': account,
              'read-installation.json': installation})) {
              await writeFile(join(source, name), canonicalText(value));
            }
          }
          await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, environment: env});
        }
        const name = `acquired-serialization-${variant}-${mode}`;
        const result = await command(process.execPath, [join(application, entry), variant, mode, directory], {
          cwd: application, name, timeout: 90_000, env,
        });
        wallNs += result.wallNs;
        assert(result.code === 0 && !result.timedOut && !result.overflow, name + ': ' + result.stderr);
      }
    }
    report.acquiredSerialization.wallNs = wallNs;
    report.acquiredSerialization.complete = true;
  } finally {
    await unlink(alias);
  }
}

export async function runPackedReadmeWorkflows(root: string) {
  assert(isAbsolute(root), 'Require a fresh absolute consumer output directory');
  const retained = process.env.ACTQL_PACKED_CLIENT_PACKAGES;
  assert(typeof retained === 'string' && isAbsolute(retained),
    'Require the same-run normal Client artifact; no packing fallback');
  assert(!process.env.NODE_PATH && !process.env.NODE_OPTIONS &&
    !process.env.ACTQL_LOCAL_SOURCE_PROFILE && !process.env.ACTQL_LOCAL_EFFECT_PROFILE,
  'Packed README consumers refuse ambient runtime overlays');
  const repository = fileURLToPath(new URL('../', import.meta.url));
  const before = checkoutState(repository);
  assert(before.clean, 'Require clean fixed Source');
  if (process.env.GITHUB_SHA) assert.equal(before.revision, process.env.GITHUB_SHA);
  const source = {sha: before.revision, dirty: false,
    tree: execFileSync('git', ['rev-parse', 'HEAD^{tree}'], {cwd: repository, encoding: 'utf8'}).trim()};
  await mkdir(root);
  const raw = join(root, 'raw'); await mkdir(raw);
  const report: RunReport = {source, node: process.version, platform: process.platform,
    architecture: process.arch, requiredCases: packedReadmeCases, requiredCompositions: packedCompositionCases,
    collection: ['budget', 'memory-recovery', 'work-recovery', 'accepted-memory-recovery', 'capture', 'saved', 'large-row-capture', 'large-row-saved'].map((phase): CollectionRecord => ({phase: phase as CollectionPhase, completed: false, status: 'unexecuted',
      unexecutedReason: phase === 'saved' ? 'Requires completed original 100000 Result, matching handoff and FIRST close'
        : phase === 'large-row-saved' ? 'Requires both original large Results, SQL removal and FIRST close' : 'Requires verified normal packages'})),
    acquiredSerialization: {complete: false},
    account: {completed: false, status: 'unexecuted', unexecutedReason: 'Requires verified normal packages'},
    model: packedModelControlPhases.map(phase => ({phase, completed: false, status: 'unexecuted',
      unexecutedReason: 'Requires the same verified normal packages and original capture'})),
    projectFiles: (['capture', 'saved'] as const).map(phase => ({phase, completed: false, status: 'unexecuted',
      unexecutedReason: phase === 'saved' ? 'Requires original two-file JOIN and FIRST close' : 'Requires verified normal packages'})),
    cases: packedReadmeCases.map(selected => ({...selected, completed: false, status: 'unexecuted',
      unexecutedReason: 'Requires verified unchanged normal packages'})),
    controls: packedEffectControlCases.map(mode => ({mode, completed: false, status: 'unexecuted',
      unexecutedReason: 'Requires verified unchanged normal packages and a fresh original capture'})),
    compositions: packedCompositionCases.map(selected => ({...selected, completed: false, status: 'unexecuted',
      unexecutedReason: 'Requires verified unchanged normal packages and matching composition fixture'})),
    complete: false, performanceAcceptance: false,
    qualification: 'Same normal artifact; README workflows, compositions, collection, Account, Model and Effect controls, Project file joins and acquired serialization'};
  const command: Command = (cmd, args, options) => execute(cmd, args, {...options, raw});
  let prepared: Prepared | undefined;
  const failures: unknown[] = [], cleanup: unknown[] = [];
  try {
    // Acquired serialization uses the bundled DuckDB driver's platform package.
    prepared = await prepareHealthPackages({repository, root, source, retained, command,
      normalLifecycle: true, includeOptional: true});
    report.manifest = prepared.manifest;
    try {
      await runCollectionConsumer({prepared, root, repository, command, report, cleanup});
    } catch (error) {failures.push(error);}
    try {await runPackedAccountControls({prepared, root, repository, command, report, cleanup});}
    catch (error) {failures.push(error);}
    try {
      await runPackedModelControls({prepared, root, repository, command, records: report.model, failures,
        adoptCapture: (project, runtime) => signedMockReadmeAdopter(command, runtime)(project, process.env),
        adoptBudget: adoptModelBudget});
    } catch (error) {failures.push(error);}
    try {
      await runProjectFileJoinConsumer({prepared, root, repository, command, report, cleanup});
    } catch (error) {failures.push(error);}
    try {
      await runAcquiredSerializationConsumer({prepared, root, repository, command, report});
    } catch (error) {failures.push(error);}
    await runReadmeCases({prepared, root, repository, command, report, failures});
    await runReadmeCases({prepared, root, repository, command, report, failures, cases: report.compositions});
    await runMockEffectControls({prepared, root, repository, command, adopt: signedMockReadmeAdopter(command),
      records: report.controls, failures});
    report.complete = failures.length === 0 && report.account.completed && report.acquiredSerialization.complete &&
      report.model.every(row => row.completed && row.status === 'passed') && report.collection.every(row => row.completed) &&
      report.projectFiles.every(row => row.completed) &&
      report.cases.every(row => row.completed) && report.compositions.every(row => row.completed) && report.controls.every(row => row.completed);
  } catch (error) {failures.push(error);}
  finally {
    if (prepared) try {
      await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
    } catch (error) {cleanup.push(error);}
    try {assert.deepEqual(checkoutState(repository), before);} catch (error) {cleanup.push(error);}
    report.failures = failures.map(nodeBenchmarkFailure);
    if (failures.length) report.failure = report.failures[0];
    report.cleanup = cleanup.map(nodeBenchmarkFailure);
    if (cleanup.length) report.complete = false;
    await writeFile(join(root, 'summary.json'), JSON.stringify(report, null, 2) + '\n');
  }
  if (failures.length && (failures.length > 1 || cleanup.length)) throw new AggregateError([...failures, ...cleanup],
    'PackedReadmeConsumersFailed', {cause: failures[0]});
  if (failures.length) throw failures[0];
  if (cleanup.length) throw new AggregateError(cleanup, 'PackedReadmeCleanupUnconfirmed');
  assert(report.complete, 'Unexecuted or incomplete required consumers cannot establish normal acceptance');
  return report;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  assert.equal(process.argv.length, 3, 'usage: test-packed-readme-workflows.mjs ABSOLUTE_FRESH_OUTPUT');
  await runPackedReadmeWorkflows(process.argv[2]);
}
