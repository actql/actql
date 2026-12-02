// Separate training observations for registered retained-results cases.
// These forced-choice runs are never performance acceptance samples.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFile} from 'node:child_process';
import {createReadStream} from 'node:fs';
import {mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {retainedCase, workloads} from
  '../../../../../benchmarks/retained-results/fixtures.mjs';
import {managedCaseConfiguration} from
  '../../../../../benchmarks/retained-results/managed-configuration.mjs';
import {admitRetainedEstimateProfile} from
  '../../../../../benchmarks/retained-results/estimate-profile.mjs';
import {registeredLocalEligibility} from
  '../../../../../benchmarks/retained-results/candidate-eligibility.mjs';
import {createManagedExampleHost} from '../examples/managed-host.mjs';

import type {RetainedEstimateProfile} from '../../../../../benchmarks/retained-results/estimate-profile.mjs';
import type {WorkerReport} from './retained-comparator.mjs';
type Candidate = 'local' | 'duckdb';
type Selection = {
  resident: boolean; nativeMilliseconds: string; nativeTaskMilliseconds: readonly string[];
  localTaskMilliseconds?: readonly string[] | null; localEligible: boolean; estimateSource: string;
};
type Host = Awaited<ReturnType<typeof createManagedExampleHost>>;
type HostRun = Awaited<ReturnType<Host['run']>>;
type CalibrationReport = Pick<WorkerReport, 'status' | 'completed' | 'preparation_diagnostics'> & {
  explanation?: {
    selection_state?: string; assessed_strategies?: readonly {rejection?: string}[];
    selection?: {tasks?: readonly {capability: string}[]};
  };
};
type CalibrationRun = Omit<HostRun, 'report'> & {report: CalibrationReport};
type CalibrationFailure = NodeJS.ErrnoException & {
  exampleReport?: CalibrationReport; examplePhase?: string;
  cleanupHandle?: {status?(): {pending: boolean} | undefined};
};

const run = promisify(execFile);
const root = fileURLToPath(new URL('../../../../../', import.meta.url));
const [workload, layout, rowsText, heldOutRowsText, ...extra] = process.argv.slice(2);
if (!workload || !layout || !/^(0|[1-9][0-9]*)$/.test(rowsText ?? '') ||
    (heldOutRowsText !== undefined && !/^(0|[1-9][0-9]*)$/.test(heldOutRowsText)) || extra.length) {
  throw new TypeError('InvalidCalibrationCaseArguments');
}
const fixture = retainedCase(workload, layout, Number(rowsText));
const heldOut = heldOutRowsText === undefined ? fixture :
  retainedCase(workload, layout, Number(heldOutRowsText));
const localEligibility = registeredLocalEligibility(fixture);
const targetLocalEligibility = registeredLocalEligibility(heldOut);
if (localEligibility.eligible !== targetLocalEligibility.eligible) {
  throw new TypeError('CalibrationEligibilityMismatch');
}
if (heldOutRowsText !== undefined && heldOut.id === fixture.id) {
  throw new TypeError('CalibrationRequiresDistinctHeldOutCase');
}
const git = async (args: string[]) => (await run('git', args, {cwd: root})).stdout.trim();
const revision = await git(['rev-parse', 'HEAD']);
if (await git(['status', '--porcelain'])) throw Error('CalibrationRequiresCleanCheckout');
const unchanged = async () => {
  if (await git(['rev-parse', 'HEAD']) !== revision ||
      await git(['status', '--porcelain'])) {
    throw Error('CalibrationSourcesChanged');
  }
};
const sha256 = (value: string) => createHash('sha256').update(value).digest('hex');
const serialize = (value: unknown) => JSON.stringify(value, (_, item) =>
  typeof item === 'bigint' ? item.toString() : item, 2);
const read = (path: string) => readFile(new URL(path,
  new URL('../../../../../', import.meta.url)), 'utf8');
const fileHash = async (path: string) => {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest('hex');
};
const contracts = {
  adoptedText: await read('adapters/connectors/duckdb/node/contracts/adopted-relation.json'),
  query: await read('spec/contracts/actql-query-acquisition.json'),
  evidence: await read('spec/contracts/actql-query-process-evidence.json'),
  receipts: await read('spec/contracts/actql-query-two-receipt.json'),
};
const directory = await mkdtemp(join(
  process.env.ACTQL_TEST_SCRATCH_ROOT ?? tmpdir(), 'actql-retained-calibration-'));
const database = join(directory, 'source.duckdb');
console.log(JSON.stringify({event: 'started', revision, caseId: fixture.id,
  heldOutCaseId: heldOut.id, directory, scope: 'forced-training-not-acceptance'}));
await run(process.execPath, [
  fileURLToPath(new URL('./create-retained-source.mjs', import.meta.url)),
  database, workload, layout, rowsText,
], {timeout: fixture.limits.timeoutMs});
const sourceSha256 = await fileHash(database);
const heldOutDatabase = heldOut === fixture ? database : join(directory, 'held-out-source.duckdb');
if (heldOut !== fixture) {
  await run(process.execPath, [
    fileURLToPath(new URL('./create-retained-source.mjs', import.meta.url)),
    heldOutDatabase, workload, layout, heldOutRowsText,
  ], {timeout: heldOut.limits.timeoutMs});
}
const heldOutSourceSha256 = await fileHash(heldOutDatabase);
const taskCount = workload === workloads[1] ? 4 : 3;
const expensive = '2147483647';
const plan = (candidate: Candidate | 'ordinary'): Selection => ({
  resident: true,
  nativeMilliseconds: candidate === 'duckdb' ? '1' : expensive,
  localTaskMilliseconds: Array<string>(taskCount).fill(candidate === 'local' ? '1' : expensive),
  nativeTaskMilliseconds: Array<string>(taskCount).fill(candidate === 'duckdb' ? '1' : expensive),
  localEligible: localEligibility.eligible,
  estimateSource: `sha256:${sha256(`calibration:${candidate}:${fixture.id}:${revision}`)}`,
});
async function runTrainingCandidate(candidate: Candidate | 'ordinary', round: number, selectedFixture = fixture,
  selectedDatabase = database, selection: Selection = plan(candidate)) {
  const config = managedCaseConfiguration(selectedFixture, contracts, selectedDatabase, directory);
  const host = await createManagedExampleHost(config.limits);
  let result: CalibrationRun | undefined;
  let observation;
  let cleanupMs = 0;
  try {
    const started = performance.now();
    result = await host.run({...config.input, ...selection},
      {run: `calibration-${round}-${candidate}`, childLimits: config.childLimits},
      AbortSignal.timeout(config.timeoutMs)) as HostRun & CalibrationRun;
    const executionMs = performance.now() - started;
    const actualRealizations = result.report.completed.map(task => task.realization);
    if (result.report.status !== 'host-tasks-completed' ||
        candidate !== 'ordinary' &&
        !actualRealizations.every(value => value === candidate)) {
      await writeFile(join(directory, `failed-${round}-${candidate}.json`),
        serialize({caseId: selectedFixture.id, selection, report: result.report,
          phases: result.phases, usage: result.usage()}));
    }
    if (result.report.status !== 'host-tasks-completed' &&
        result.report.explanation?.selection_state === 'no_feasible' &&
        result.report.explanation?.assessed_strategies?.length! > 0 &&
        result.report.explanation!.assessed_strategies!.every(value =>
          value.rejection === 'retention_limit' ||
          value.rejection === 'execution_limit' ||
          value.rejection === 'transfer_limit')) {
      throw Object.assign(new Error('TrainingCapacityInfeasible'),
        {code: 'TrainingCapacityInfeasible'});
    }
    // A mixed strategy cannot measure the forced candidate, even if a later
    // task also fails. Preserve the full failed report and release its holding
    // before the matrix runner tries the next registered training size.
    const selectedTasks = result.report.explanation?.selection?.tasks;
    if (candidate !== 'ordinary' && Array.isArray(selectedTasks) &&
        selectedTasks.length === taskCount &&
        selectedTasks.some(task => task.capability !== candidate)) {
      throw Object.assign(new Error(`CalibrationCandidateMismatch:${candidate}`),
        {code: 'TrainingCandidateNotSelected'});
    }
    assert.equal(result.report.status, 'host-tasks-completed');
    assert.equal(result.report.completed.length, taskCount);
    const selectedExpectedCid = selectedFixture.identity().rowsCid;
    assert.equal(result.completion(taskCount)?.descriptor.rows_cid, selectedExpectedCid);
    assert(result.report.completed.every(task => task.outputRepresentation === 'retained-file'));
    const tasks = result.report.completed;
    if (candidate !== 'ordinary') {
      if (!tasks.every(task => task.realization === candidate)) {
        throw Object.assign(new Error(`CalibrationCandidateMismatch:${candidate}`),
          {code: 'TrainingCandidateNotSelected'});
      }
    }
    const elapsed = tasks.map(task => task.taskElapsedMilliseconds);
    assert(elapsed.every((value): value is number => Number.isFinite(value) && value! >= 0),
      'CalibrationMissingTaskInterval');
    observation = {round, candidate, taskElapsedMilliseconds: elapsed,
      executionMs, warmMs: elapsed.reduce((sum, value) => sum + value, 0),
      caseId: selectedFixture.id, selection, outputCid: selectedExpectedCid,
      taskRealizations: tasks.map(task => task.realization),
      tasks, hostPhases: result.phases,
      workerPreparationDetails: result.report.preparation_diagnostics,
      usage: result.usage()};
  } catch (error) {
    // A failed execution can also make the worker's release command fail, so
    // host.run may reject after receiving a complete diagnostic report. Only
    // classify a mixed forced candidate when close has settled every owner.
    const report = (error as CalibrationFailure | undefined)?.exampleReport;
    const selectedTasks = report?.explanation?.selection?.tasks;
    if (candidate !== 'ordinary' && (error as CalibrationFailure | undefined)?.examplePhase === 'release' &&
        (error as CalibrationFailure | undefined)?.cleanupHandle?.status?.()?.pending === false &&
        Array.isArray(selectedTasks) && selectedTasks.length === taskCount &&
        selectedTasks.some(task => task.capability !== candidate)) {
      await writeFile(join(directory, `failed-${round}-${candidate}.json`),
        serialize({caseId: selectedFixture.id, selection, report}));
      throw Object.assign(new Error(`CalibrationCandidateMismatch:${candidate}`, {cause: error}),
        {code: 'TrainingCandidateNotSelected'});
    }
    throw error;
  } finally {
    if (result) {
      const started = performance.now();
      await result.close();
      cleanupMs = performance.now() - started;
      assert.equal(result.cleanupHandle.status().pending, false);
      for (let task = 1; task <= taskCount; task++) {
        // An earlier producer may have been released after its last consumer.
        // Close must release every completion that still exists.
        const completion: ReturnType<HostRun['completion']> = result.completion(task);
        if (completion) assert.equal(completion.retained, false);
      }
    }
  }
  return {...observation, cleanupMs, releaseConfirmed: true};
}
const observations: Awaited<ReturnType<typeof runTrainingCandidate>>[] = [];
const expectedCid = fixture.identity().rowsCid;
try {
  for (let round = 0; round < 3; round++) {
    for (const candidate of localEligibility.eligible
      ? round % 2 === 0 ? ['local', 'duckdb'] as const : ['duckdb', 'local'] as const
      : ['duckdb'] as const) {
      await unchanged();
      const observation = await runTrainingCandidate(candidate, round);
      assert.equal(await fileHash(database), sourceSha256,
        'CalibrationSourceChanged');
      observations.push(observation);
      await writeFile(join(directory, `training-${round}-${candidate}.json`),
        serialize(observation));
      console.log(JSON.stringify({event: 'training', round, candidate,
        elapsed: observation.taskElapsedMilliseconds,
        cleanupMs: observation.cleanupMs}));
    }
  }
  await unchanged();
  const median = (values: readonly number[]) => [...values].sort((a, b) => a - b)[1];
  const rates = (candidate: Candidate) => Array.from({length: taskCount}, (_, task) => {
    const samples = observations.filter(value => value.candidate === candidate)
      .map(value => value.taskElapsedMilliseconds[task]);
    return String(Math.max(1, Math.ceil(median(samples))));
  });
  const training = {version: 'actql-retained-calibration/0.1', revision,
    caseId: fixture.id, sourceSha256,
    sourceDefinitionSha256: sha256(fixture.createSourceSql),
    programSha256: sha256(JSON.stringify(fixture.program())),
    expectedRowsCid: expectedCid, runtime: process.version,
    localEligibility,
    method: localEligibility.eligible
      ? 'three alternating forced-choice training rounds per registered case; median task interval rounded up to milliseconds'
      : 'three forced DuckDB rounds; Local excluded by registered output text lower bound',
    acceptanceEligible: false, observations};
  const trainingBytes = serialize(training);
  const trainingSha256 = sha256(trainingBytes);
  const profile = {version: 'actql-retained-estimate-profile/0.1', revision,
    trainingCaseId: fixture.id, targetCaseId: heldOut.id, trainingSha256,
    trainingSourceSha256: sourceSha256,
    targetSourceSha256: heldOutSourceSha256,
    trainingSourceDefinitionSha256: training.sourceDefinitionSha256,
    targetSourceDefinitionSha256: sha256(heldOut.createSourceSql),
    trainingProgramSha256: training.programSha256,
    targetProgramSha256: sha256(JSON.stringify(heldOut.program())),
    localEligibility: targetLocalEligibility,
    localTaskMilliseconds: localEligibility.eligible ? rates('local') : null,
    nativeTaskMilliseconds: rates('duckdb'),
    acceptanceEligible: false,
    scope: 'measured training profile requiring held-out selection and obligation admission'};
  const admitted = heldOut === fixture ? undefined : admitRetainedEstimateProfile({
    profile, trainingBytes, trainingFixture: fixture, targetFixture: heldOut,
    revision, targetSourceSha256: heldOutSourceSha256,
  });
  await writeFile(join(directory, 'training.json'), trainingBytes);
  await writeFile(join(directory, 'profile.json'), serialize(profile));
  const ordinary = await runTrainingCandidate('ordinary', 3, heldOut, heldOutDatabase, {
    resident: true,
    nativeMilliseconds: '1',
    ...(localEligibility.eligible ? {
      localTaskMilliseconds: admitted?.localTaskMilliseconds ?? profile.localTaskMilliseconds,
    } : {}),
    nativeTaskMilliseconds: admitted?.nativeTaskMilliseconds ?? profile.nativeTaskMilliseconds,
    localEligible: targetLocalEligibility.eligible,
    estimateSource: admitted?.estimateSource ?? `sha256:${trainingSha256}`,
  });
  assert.equal(await fileHash(heldOutDatabase), heldOutSourceSha256,
    'CalibrationHeldOutSourceChanged');
  await writeFile(join(directory, 'ordinary-choice.json'), serialize({
    ...ordinary, scope: heldOut === fixture
      ? 'same-case held-out execution, not held-out workload'
      : 'distinct registered workload size, not formal calibration acceptance',
    trainingCaseId: fixture.id,
    heldOutSourceSha256,
    acceptanceEligible: false,
  }));
  console.log(JSON.stringify({event: 'finished', directory, caseId: fixture.id,
    heldOutCaseId: heldOut.id,
    trainingSha256, localTaskMilliseconds: profile.localTaskMilliseconds,
    nativeTaskMilliseconds: profile.nativeTaskMilliseconds,
    ordinaryTaskRealizations: ordinary.taskRealizations}));
} catch (error) {
  await writeFile(join(directory, 'failure.json'), serialize({caseId: fixture.id,
    heldOutCaseId: heldOut.id, revision, sourceSha256, heldOutSourceSha256, observations,
    error: {name: (error as NodeJS.ErrnoException).name, message: (error as NodeJS.ErrnoException).message, code: (error as NodeJS.ErrnoException).code}}));
  throw error;
}
