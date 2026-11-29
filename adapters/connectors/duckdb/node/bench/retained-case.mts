// Fresh-process diagnostic leg usable against an explicit clean checkout.
// This does not register a new acceptance threshold or calibrate selection.
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile} from 'node:fs/promises';
import {createReadStream} from 'node:fs';
import {createHash} from 'node:crypto';
import {resolve, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {getCompileCacheDir} from 'node:module';
import assert from 'node:assert/strict';
import type {retainedCase as RetainedCaseFactory} from '../../../../../benchmarks/retained-results/fixtures.mjs';
import type {productResidentOffer as ProductResidentOffer} from '../../../../../benchmarks/retained-results/managed-configuration.mjs';
import type {admitRetainedEstimateProfile as AdmitEstimate} from '../../../../../benchmarks/retained-results/estimate-profile.mjs';
import type {admitRetainedProductSample as AdmitSample} from '../../../../../benchmarks/retained-results/product-sample-admission.mjs';
import type {runRetainedComparator as RunComparator} from './retained-comparator.mjs';

const [checkout, database, directory, workload, layout, rowText,
  nativeMilliseconds = '1', estimateProfileDirectory, ...extra] = process.argv.slice(2);
if (!checkout || !database || !directory || !/^\d+$/.test(rowText ?? '') || extra.length) {
  throw new TypeError('InvalidRetainedDiagnosticArguments');
}
const root = resolve(checkout);
const git = async (args: string[]) => (await promisify(execFile)('git', args, {cwd: root})).stdout.trim();
const revision = await git(['rev-parse', 'HEAD']);
if (await git(['status', '--porcelain'])) throw Error('DiagnosticCheckoutDirty');
const load = (path: string) => import(pathToFileURL(join(root, path)).href);
const {retainedCase}: {retainedCase: typeof RetainedCaseFactory} = await load('benchmarks/retained-results/fixtures.mjs');
const {runRetainedComparator}: {runRetainedComparator: typeof RunComparator} = await load('adapters/connectors/duckdb/node/bench/retained-comparator.mjs');
const {productResidentOffer}: {productResidentOffer: typeof ProductResidentOffer} = await load('benchmarks/retained-results/managed-configuration.mjs');
const {admitRetainedEstimateProfile}: {admitRetainedEstimateProfile: typeof AdmitEstimate} = await load('benchmarks/retained-results/estimate-profile.mjs');
const {admitRetainedProductSample}: {admitRetainedProductSample: typeof AdmitSample} = await load(
  'benchmarks/retained-results/product-sample-admission.mjs');
const fixture = retainedCase(workload, layout, Number(rowText));
const fileHash = async (path: string) => {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest('hex');
};
const read = (path: string) => readFile(join(root, path), 'utf8');
const contracts = {
  adoptedText: await read('adapters/connectors/duckdb/node/contracts/adopted-relation.json'),
  query: await read('spec/contracts/actql-query-acquisition.json'),
  evidence: await read('spec/contracts/actql-query-process-evidence.json'),
  receipts: await read('spec/contracts/actql-query-two-receipt.json'),
};
try {
  let estimates: ReturnType<typeof admitRetainedEstimateProfile> | undefined;
  let calibration: Parameters<typeof admitRetainedProductSample>[0]['calibration'];
  if (estimateProfileDirectory !== undefined) {
    const profileRoot = resolve(estimateProfileDirectory);
    const [profileText, trainingBytes, trainingSourceHash, targetSourceHash] =
      await Promise.all([
        readFile(join(profileRoot, 'profile.json'), 'utf8'),
        readFile(join(profileRoot, 'training.json'), 'utf8'),
        fileHash(join(profileRoot, 'source.duckdb')),
        fileHash(resolve(database)),
      ]);
    const profile = JSON.parse(profileText);
    const [trainingWorkload, trainingLayout, trainingRows, ...remaining] =
      String(profile.trainingCaseId).split('/');
    if (remaining.length || !/^(0|[1-9][0-9]*)$/.test(trainingRows ?? '')) {
      throw new Error('InvalidCalibrationTrainingCase');
    }
    const trainingFixture = retainedCase(trainingWorkload, trainingLayout,
      Number(trainingRows));
    estimates = admitRetainedEstimateProfile({profile, trainingBytes,
      trainingFixture, targetFixture: fixture, revision,
      targetSourceSha256: targetSourceHash});
    if (trainingSourceHash !== profile.trainingSourceSha256) {
      throw new Error('CalibrationTrainingSourceChanged');
    }
    calibration = {verified: true, trainingCaseId: estimates.trainingCaseId,
      targetCaseId: estimates.targetCaseId,
      estimateSource: estimates.estimateSource,
      targetSourceSha256: targetSourceHash};
  }
  const localTaskMilliseconds = estimates?.localTaskMilliseconds;
  assert(!estimates?.localEligible || localTaskMilliseconds != null, 'InvalidTaskEstimates');
  const report = await runRetainedComparator(fixture, contracts, resolve(database), resolve(directory),
    {resident: productResidentOffer,
      nativeMilliseconds: estimates?.nativeTaskMilliseconds[0] ?? nativeMilliseconds,
      ...(estimates ? {localEligible: estimates.localEligible,
        ...(estimates.localEligible ? {
          localTaskMilliseconds: localTaskMilliseconds ?? undefined,
        } : {}),
        nativeTaskMilliseconds: estimates.nativeTaskMilliseconds,
        estimateSource: estimates.estimateSource} : {})});
  if (calibration && await fileHash(resolve(database)) !== calibration.targetSourceSha256) {
    throw new Error('CalibrationTargetSourceChanged');
  }
  if (revision !== await git(['rev-parse', 'HEAD']) || await git(['status', '--porcelain'])) {
    throw Error('DiagnosticSourcesChanged');
  }
  const productAdmission = estimates ? admitRetainedProductSample({fixture,
    estimates, calibration, report}) : undefined;
  console.log(JSON.stringify({revision,
    nodeCompileCacheDirectory: getCompileCacheDir?.(),
    acceptanceEligible: productAdmission?.accepted === true,
    productAdmission,
    calibration: calibration ?? 'explicit diagnostic estimates; not calibrated ordinary selection',
    initialPlacement: 'fixture database; no preexisting resident copies', report}));
} catch (error) {
  const failure = error as NodeJS.ErrnoException;
  console.log(JSON.stringify({revision, caseId: fixture.id, status: 'failed', acceptanceEligible: false,
    error: {name: failure.name, message: failure.message, code: failure.code}}));
  process.exitCode = 1;
}
