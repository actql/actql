import {execFile} from 'node:child_process';
import {mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {join, resolve, sep} from 'node:path';
import {promisify} from 'node:util';
import {retainedCase, retainedMatrix, workloads} from './fixtures.mjs';
import {assessEquivalentMatrix, formatEquivalentMatrix} from
  './equivalent-matrix-assessment.mjs';
import {runNativeDirectPair} from './native-direct-pair.mjs';
import type {EquivalentPair} from './equivalent-series-assessment.mjs';

type Fixture = ReturnType<typeof retainedMatrix>[number];
type Target = {checkout: string; outputDirectory: string; target: Fixture; position: number};
type Calibration = {directory: string; database: string};
type NativeProfile = NonNullable<Parameters<typeof runNativeDirectPair>[0]['nativeEstimateProfile']>;
type ErrorFields = {name?: string; code?: string; message?: string};
type Pair = EquivalentPair & {error?: ReturnType<typeof failure>};
type PairInput = {fixture: Fixture; checkout: string; database: string; directory: string; index: number};
type RunOptions = {
  checkout: string; outputDirectory: string; caseId?: string; productProfile?: string;
  nativeCalibrate?: (input: Target) => Promise<NativeProfile>;
  nativeSource?: (input: Target) => Promise<Calibration>;
  runNativePair?: (input: PairInput & {nativeEstimateProfile?: NativeProfile}) => Promise<Pair>;
  inspect?: typeof inspectCheckout;
};
type MatrixRecord = {caseId: string; host: 'native'; experimentCondition: string;
  trainingCaseId: string | undefined; status: string; pairs: Pair[];
  trainingAttempts: {trainingCaseId: string; status: string; profile?: string; error?: ReturnType<typeof failure>}[];
  calibrationDirectory?: string; productProfile?: string; nativeEstimateSource?: string;
  error?: ReturnType<typeof failure>; reason?: string};


const exec = promisify(execFile);

async function inspectCheckout(checkout: string) {
  const git = async (args: string[]) => (await exec('git', args, {cwd: checkout})).stdout.trim();
  return {revision: await git(['rev-parse', 'HEAD']),
    dirty: Boolean(await git(['status', '--porcelain']))};
}

const failure = (error: ErrorFields | undefined) => Object.freeze({
  name: error?.name ?? 'Error',
  code: error?.code,
  message: error?.message ?? String(error),
});

async function calibrateNativeSelected({checkout, outputDirectory, target, position}: Target): Promise<NativeProfile> {
  const training = retainedCase(target.workload, target.layout,
    target.rows === 100 ? 1000 : 100);
  const path = join(outputDirectory, `native-calibration-${position}.json`);
  const script = join(checkout,
    'benchmarks/retained-results/native-estimate-calibration.mjs');
  await exec(process.execPath, [script, training.id, target.id, path], {
    cwd: checkout, timeout: 10 * target.limits.timeoutMs,
    maxBuffer: 4 * 1024 * 1024});
  const profile: NativeProfile & {status?: string} = JSON.parse(await readFile(path, 'utf8'));
  if (profile.status !== 'completed' || profile.targetCaseId !== target.id) {
    throw new Error('InvalidNativeCalibrationResult');
  }
  return profile;
}

async function prepareNativeHeldOutSource({checkout, outputDirectory, target,
  position}: Target) {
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
  caseId,
  nativeCalibrate = calibrateNativeSelected,
  nativeSource = prepareNativeHeldOutSource,
  runNativePair = runNativeDirectPair,
  inspect = inspectCheckout, productProfile = 'native-direct'}: RunOptions) {
  if (typeof checkout !== 'string' || !checkout.length ||
      typeof outputDirectory !== 'string' || !outputDirectory.length ||
      (caseId !== undefined && (typeof caseId !== 'string' || !caseId.length)) ||
      typeof nativeCalibrate !== 'function' ||
      typeof nativeSource !== 'function' ||
      typeof runNativePair !== 'function' ||
      typeof inspect !== 'function' ||
      productProfile !== 'native-direct') {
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
  if (!/^[0-9a-f]{40}$/.test(revision ?? '') || initial.dirty) {
    throw new Error('EquivalentMatrixRequiresCleanCheckout');
  }
  await mkdir(destination, {recursive: true});
  if ((await readdir(destination)).length) throw new Error('EquivalentMatrixOutputMustBeEmpty');
  const records: MatrixRecord[] = [];
  const selected = caseId === undefined ? fixtures : fixtures.filter(value => value.id === caseId);
  for (const [position, fixture] of selected.entries()) {
    // Host is an explicit experiment condition, never inferred from rows.
    const record: MatrixRecord = {caseId: fixture.id, host: 'native',
      experimentCondition: 'explicit-host', trainingCaseId: undefined,
      status: 'incomplete', trainingAttempts: [], pairs: []};
    const path = join(destination, `case-${String(position).padStart(2, '0')}.json`);
    records.push(record);
    try {
      const nativeProfile = await nativeCalibrate({checkout: root,
        outputDirectory: destination, target: fixture, position});
      record.trainingCaseId = nativeProfile.trainingCaseId;
      record.trainingAttempts.push({
        trainingCaseId: nativeProfile.trainingCaseId,
        profile: 'native-direct', status: 'completed',
      });
      const calibrated = await nativeSource({checkout: root,
        outputDirectory: destination, target: fixture, position});
      record.calibrationDirectory = calibrated.directory;
      record.productProfile = productProfile;
      record.nativeEstimateSource = nativeProfile.estimateSource;
      for (let index = 0; index < 7; index++) {
        try {
          record.pairs.push(await runNativePair({fixture, checkout: root,
            database: calibrated.database, directory: calibrated.directory,
            nativeEstimateProfile: nativeProfile, index}));
        } catch (error) {
          record.pairs.push({index, caseId: fixture.id, status: 'failed',
            acceptanceEligible: false, error: failure(error as ErrorFields)});
        }
        await writeFile(path, JSON.stringify(record, null, 2));
      }
    } catch (error) {
      record.error = failure(error as ErrorFields);
    }
    const assessment = assessEquivalentMatrix([record], revision).cases.find(
      value => value.caseId === fixture.id)!;
    record.status = assessment.status;
    record.reason = (assessment as {reason?: string}).reason;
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
