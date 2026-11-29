import {execFile} from 'node:child_process';
import {mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {join, resolve, sep} from 'node:path';
import {promisify} from 'node:util';
import {retainedCase, retainedMatrix} from './fixtures.mjs';
import {assessEquivalentMatrix, formatEquivalentMatrix} from
  './equivalent-matrix-assessment.mjs';
import {runMatchedEquivalentPair} from
  '../../adapters/connectors/duckdb/node/bench/matched-equivalent-pair.mjs';
import {runNativeDirectPair} from './native-direct-pair.mjs';
import type {EquivalentPair} from './equivalent-series-assessment.mjs';
import type {NativeFreshEstimateProfile} from './native-estimate-profile.mjs';

type Fixture = ReturnType<typeof retainedCase>;
type NodeCalibrationInput = {checkout: string; outputDirectory: string; training: Fixture; target: Fixture};
type NativeCalibrationInput = {checkout: string; outputDirectory: string; target: Fixture; position: number};
type Calibration = {directory: string; database: string};
type CalibrationEvent = {event: string; directory?: string; caseId?: string; heldOutCaseId?: string};
type ProductProfile = 'node-managed' | 'native-direct';
type PairOutcome = EquivalentPair & {error?: ReturnType<typeof failure>};
type CaseRecord = {
  caseId: string; host: 'node' | 'native'; experimentCondition: 'explicit-host'; trainingCaseId?: string;
  status: string; reason?: string; trainingAttempts: {trainingCaseId: string; profile?: 'native-direct';
    status: 'failed' | 'completed'; error?: ReturnType<typeof failure>}[]; pairs: PairOutcome[];
  calibrationDirectory?: string; productProfile?: ProductProfile; nativeEstimateSource?: string;
  error?: ReturnType<typeof failure>;
};
type MatrixOptions = {
  checkout: string; outputDirectory: string; caseId?: string; productProfile?: ProductProfile;
  calibrate?: (input: NodeCalibrationInput) => Promise<Calibration>;
  runPair?: (input: Parameters<typeof runMatchedEquivalentPair>[0]) => Promise<PairOutcome>;
  nativeCalibrate?: (input: NativeCalibrationInput) => Promise<NativeFreshEstimateProfile>;
  nativeSource?: (input: NativeCalibrationInput) => Promise<Calibration>;
  runNativePair?: (input: Parameters<typeof runNativeDirectPair>[0] & {index: number}) => Promise<PairOutcome>;
  inspect?: typeof inspectCheckout;
};

const exec = promisify(execFile);

async function inspectCheckout(checkout: string) {
  const git = async (args: string[]) => (await exec('git', args, {cwd: checkout})).stdout.trim();
  return {revision: await git(['rev-parse', 'HEAD']),
    dirty: Boolean(await git(['status', '--porcelain']))};
}

function trainingFixtures(target: Fixture) {
  // Training-only sizes never change the registered evaluation denominator.
  // Prefer the nearest smaller case, then descend only when that candidate
  // cannot be forced under the unchanged physical capacity.
  const sizes = [100, 1000, 10000, 100000, 1000000];
  const lower = sizes.filter(rows => rows < target.rows).sort((a, b) => b - a);
  const higher = sizes.filter(rows => rows > target.rows).sort((a, b) => a - b);
  return (lower.length ? lower : higher.slice(0, 1)).map(rows =>
    retainedCase(target.workload, target.layout, rows));
}

async function defaultCalibrate({checkout, outputDirectory, training, target}: NodeCalibrationInput) {
  const script = join(checkout,
    'adapters/connectors/duckdb/node/bench/calibrate-retained-case.mjs');
  let stdout: string;
  try {
    ({stdout} = await exec(process.execPath,
      [script, target.workload, target.layout, String(training.rows), String(target.rows)],
      {cwd: checkout, env: {...process.env, ACTQL_TEST_SCRATCH_ROOT: outputDirectory},
        timeout: 10 * Math.max(training.limits.timeoutMs, target.limits.timeoutMs),
        maxBuffer: 4 * 1024 * 1024}));
  } catch (error) {
    const failure = error as NodeJS.ErrnoException & {stdout?: string};
    const started = String(failure.stdout ?? '').trim().split('\n').map((line): CalibrationEvent | undefined => {
      try { return JSON.parse(line); } catch { return undefined; }
    }).find(event => event?.event === 'started');
    const directory = started?.directory;
    if (directory && resolve(directory).startsWith(resolve(outputDirectory) + sep) &&
        started?.caseId === training.id && started.heldOutCaseId === target.id) {
      try {
        const failed = JSON.parse(await readFile(join(directory, 'failure.json'), 'utf8'));
        if (failed.revision === (await inspectCheckout(checkout)).revision &&
            failed.caseId === training.id && failed.heldOutCaseId === target.id &&
            ['TrainingCapacityInfeasible', 'TrainingCandidateNotSelected']
              .includes(failed.error?.code)) {
          failure.code = failed.error.code;
        }
      } catch { /* Keep the actual child failure when no trusted record exists. */ }
    }
    throw error;
  }
  const events = stdout.trim().split('\n').map((line): CalibrationEvent => JSON.parse(line));
  const finished = events.findLast(event => event.event === 'finished');
  const directory = finished?.directory;
  if (!directory || !resolve(directory).startsWith(resolve(outputDirectory) + sep) ||
      finished?.caseId !== training.id || finished.heldOutCaseId !== target.id) {
    throw new Error('InvalidCalibrationResult');
  }
  const profile = JSON.parse(await readFile(join(directory, 'profile.json'), 'utf8'));
  if (profile.trainingCaseId !== training.id || profile.targetCaseId !== target.id) {
    throw new Error('ForeignCalibrationProfile');
  }
  return Object.freeze({directory, database: join(directory, 'held-out-source.duckdb'),
    trainingCaseId: training.id});
}

function failure(error: unknown) {
  const cause = error as NodeJS.ErrnoException | null | undefined;
  return Object.freeze({name: cause?.name ?? 'Error', code: cause?.code,
    message: cause?.message ?? String(error)});
}

async function calibrateNativeSelected({checkout, outputDirectory, target, position}: NativeCalibrationInput) {
  const training = retainedCase(target.workload, target.layout,
    target.rows === 100 ? 1000 : 100);
  const path = join(outputDirectory, `native-calibration-${position}.json`);
  const script = join(checkout,
    'benchmarks/retained-results/native-estimate-calibration.mjs');
  await exec(process.execPath, [script, training.id, target.id, path], {
    cwd: checkout, timeout: 10 * target.limits.timeoutMs,
    maxBuffer: 4 * 1024 * 1024});
  const profile: NativeFreshEstimateProfile & {status: string} = JSON.parse(await readFile(path, 'utf8'));
  if (profile.status !== 'completed' || profile.targetCaseId !== target.id) {
    throw new Error('InvalidNativeCalibrationResult');
  }
  return profile;
}

async function prepareNativeHeldOutSource({checkout, outputDirectory, target,
  position}: NativeCalibrationInput) {
  const directory = join(outputDirectory, `native-source-${position}`);
  await mkdir(directory);
  const database = join(directory, 'held-out-source.duckdb');
  const script = join(checkout,
    'adapters/connectors/duckdb/node/bench/create-retained-source.mjs');
  await exec(process.execPath, [script, database, target.workload,
    target.layout, String(target.rows)], {
    cwd: checkout, timeout: target.limits.timeoutMs,
    maxBuffer: 4 * 1024 * 1024});
  return Object.freeze({directory, database});
}

// Persist every registered case and each attempted pair before advancing.
// A missing, failed or unqualified case remains in the matrix denominator.
export async function runEquivalentMatrix({checkout, outputDirectory,
  caseId, calibrate = defaultCalibrate, runPair = runMatchedEquivalentPair,
  nativeCalibrate = calibrateNativeSelected,
  nativeSource = prepareNativeHeldOutSource,
  runNativePair = runNativeDirectPair,
  inspect = inspectCheckout, productProfile = 'node-managed'}: MatrixOptions) {
  if (typeof checkout !== 'string' || !checkout.length ||
      typeof outputDirectory !== 'string' || !outputDirectory.length ||
      (caseId !== undefined && (typeof caseId !== 'string' || !caseId.length)) ||
      typeof calibrate !== 'function' || typeof runPair !== 'function' ||
      typeof nativeCalibrate !== 'function' ||
      typeof nativeSource !== 'function' ||
      typeof runNativePair !== 'function' ||
      typeof inspect !== 'function' ||
      !['node-managed', 'native-direct'].includes(productProfile)) {
    throw new TypeError('InvalidEquivalentMatrixRun');
  }
  const fixtures = retainedMatrix();
  if (caseId !== undefined && !fixtures.some(value => value.id === caseId)) {
    throw new TypeError('UnregisteredEquivalentCase');
  }
  const root = resolve(checkout);
  const destination = resolve(outputDirectory);
  if (destination === root || destination.startsWith(root + sep)) {
    throw new TypeError('EquivalentMatrixOutputInsideCheckout');
  }
  const initial = await inspect(root);
  const revision = initial?.revision;
  if (revision === undefined || !/^[0-9a-f]{40}$/.test(revision) || initial.dirty) {
    throw new Error('EquivalentMatrixRequiresCleanCheckout');
  }
  await mkdir(destination, {recursive: true});
  if ((await readdir(destination)).length) throw new Error('EquivalentMatrixOutputMustBeEmpty');
  const records: CaseRecord[] = [];
  const selected = caseId === undefined ? fixtures : fixtures.filter(value => value.id === caseId);
  for (const [position, fixture] of selected.entries()) {
    // Host is an explicit experiment condition, never inferred from rows.
    const useNative = productProfile === 'native-direct';
    const record: CaseRecord = {caseId: fixture.id, host: useNative ? 'native' : 'node',
      experimentCondition: 'explicit-host', trainingCaseId: undefined,
      status: 'incomplete', trainingAttempts: [], pairs: []};
    const path = join(destination, `case-${String(position).padStart(2, '0')}.json`);
    records.push(record);
    try {
      let calibrated: Calibration | undefined, nativeProfile: NativeFreshEstimateProfile | undefined;
      if (useNative) {
        nativeProfile = await nativeCalibrate({checkout: root,
          outputDirectory: destination, target: fixture, position});
        record.trainingCaseId = nativeProfile.trainingCaseId;
        record.trainingAttempts.push({
          trainingCaseId: nativeProfile.trainingCaseId,
          profile: 'native-direct', status: 'completed',
        });
        calibrated = await nativeSource({checkout: root,
          outputDirectory: destination, target: fixture, position});
      } else {
        for (const training of trainingFixtures(fixture)) {
          try {
            calibrated = await calibrate({checkout: root,
              outputDirectory: destination, training, target: fixture});
            record.trainingCaseId = training.id;
            record.trainingAttempts.push({trainingCaseId: training.id,
              status: 'completed'});
            break;
          } catch (error) {
            record.trainingAttempts.push({trainingCaseId: training.id,
              status: 'failed', error: failure(error)});
            await writeFile(path, JSON.stringify(record, null, 2));
            const code = (error as NodeJS.ErrnoException).code;
            if (code !== 'TrainingCapacityInfeasible' &&
                code !== 'TrainingCandidateNotSelected') throw error;
          }
        }
        if (!calibrated) throw new Error('NoFeasibleIndependentTrainingCase');
      }
      record.calibrationDirectory = calibrated.directory;
      record.productProfile = useNative ? 'native-direct' : 'node-managed';
      if (nativeProfile) record.nativeEstimateSource = nativeProfile.estimateSource;
      for (let index = 0; index < 7; index++) {
        try {
          record.pairs.push(useNative
            ? await runNativePair({fixture, checkout: root,
              database: calibrated.database, directory: calibrated.directory,
              nativeEstimateProfile: nativeProfile, index})
            : await runPair({fixture, checkout: root,
              database: calibrated.database, directory: calibrated.directory,
              estimateProfileDirectory: calibrated.directory, index}));
        } catch (error) {
          record.pairs.push({index, caseId: fixture.id, status: 'failed',
            acceptanceEligible: false, error: failure(error)});
        }
        await writeFile(path, JSON.stringify(record, null, 2));
      }
    } catch (error) {
      record.error = failure(error);
    }
    const assessment = assessEquivalentMatrix([record], revision).cases.find(
      value => value.caseId === fixture.id);
    if (assessment === undefined) throw new Error('RegisteredEquivalentCaseMissing');
    record.status = assessment.status;
    record.reason = 'reason' in assessment ? assessment.reason : undefined;
    await writeFile(path, JSON.stringify(record, null, 2));
    await writeFile(join(destination, 'progress.json'), JSON.stringify({revision,
      selectedCases: selected.length, completedCases: records.length,
      records}, null, 2));
    const current = await inspect(root);
    if (current.revision !== revision || current.dirty) {
      throw new Error('EquivalentMatrixSourcesChanged');
    }
  }
  const assessment = assessEquivalentMatrix(records, revision);
  await writeFile(join(destination, 'assessment.json'), JSON.stringify(assessment, null, 2));
  await writeFile(join(destination, 'assessment.md'), formatEquivalentMatrix(assessment));
  return Object.freeze({revision, outputDirectory: destination, assessment});
}
