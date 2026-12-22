import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {retainedMatrix} from './fixtures.mjs';
import {runEquivalentMatrix} from './equivalent-matrix-runner.mjs';
import type {NativeFreshEstimateProfile} from './native-estimate-profile.mjs';

const checkout = new URL('../../', import.meta.url).pathname;
const profile = (target: ReturnType<typeof retainedMatrix>[number]) => ({
  trainingCaseId: `${target.workload}/${target.layout}/${target.rows === 100 ? 1000 : 100}`,
  estimateSource: 'sha256:' + 'b'.repeat(64),
}) as NativeFreshEstimateProfile;

test('one failed calibration does not drop any of the 27 registered cases', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-equivalent-matrix-'));
  const outputDirectory = join(directory, 'results');
  const [first] = retainedMatrix();
  let calls = 0;
  try {
    const result = await runEquivalentMatrix({checkout, outputDirectory,
      inspect: async () => ({revision: 'a'.repeat(40), dirty: false}),
      nativeCalibrate: async ({target}) => {
        if (target.id === first.id) throw new Error('CalibratorUnavailable');
        return profile(target);
      },
      nativeSource: async () => ({directory, database: join(directory, 'unused.duckdb')}),
      runNativePair: async ({fixture, index}) => {
        calls++;
        return {index, caseId: fixture.id, status: 'failed',
          acceptanceEligible: false};
      }});
    assert.equal(result.assessment.status, 'incomplete');
    assert.equal(result.assessment.receivedRecords, 27);
    assert.equal(calls, 26 * 7);
    const firstRecord = JSON.parse(await readFile(join(outputDirectory,
      'case-00.json')) as unknown as string);
    assert.equal(firstRecord.error.message, 'CalibratorUnavailable');
    const finalRecord = JSON.parse(await readFile(join(outputDirectory,
      'case-26.json')) as unknown as string);
    assert.equal(finalRecord.pairs.length, 7);
    const progress = JSON.parse(await readFile(join(outputDirectory,
      'progress.json')) as unknown as string);
    assert.equal(progress.completedCases, 27);
    assert.equal(progress.records.length, 27);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});

test('a one-case rehearsal remains incomplete for the full matrix', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-equivalent-matrix-'));
  const outputDirectory = join(directory, 'results');
  const target = retainedMatrix()[1];
  try {
    const result = await runEquivalentMatrix({checkout, outputDirectory,
      inspect: async () => ({revision: 'a'.repeat(40), dirty: false}),
      caseId: target.id,
      nativeCalibrate: async ({target}) => profile(target),
      nativeSource: async () => ({directory, database: join(directory, 'unused.duckdb')}),
      runNativePair: async ({fixture, index}) => ({index, caseId: fixture.id,
        status: 'failed', acceptanceEligible: false})});
    assert.equal(result.assessment.status, 'incomplete');
    assert.equal(result.assessment.receivedRecords, 1);
    assert.equal(result.assessment.cases.length, 27);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});

test('Native cases prepare the held-out source once before running the pairs', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-equivalent-matrix-'));
  const outputDirectory = join(directory, 'results');
  const target = retainedMatrix().find(value =>
    value.rows === 10000 && value.workload !== retainedMatrix()[0].workload)!;
  let nativeCalibrations = 0, nativeSources = 0, nativePairs = 0;
  try {
    const result = await runEquivalentMatrix({checkout, outputDirectory,
      inspect: async () => ({revision: 'a'.repeat(40), dirty: false}),
      caseId: target.id, productProfile: 'native-direct',
      nativeCalibrate: async () => {
        nativeCalibrations++;
        return {trainingCaseId:
          `${target.workload}/${target.layout}/100`,
        estimateSource: 'sha256:' + 'b'.repeat(64)} as NativeFreshEstimateProfile;
      },
      nativeSource: async () => {
        nativeSources++;
        return {directory, database: join(directory, 'held-out.duckdb')};
      },
      runNativePair: async ({fixture, index}) => {
        nativePairs++;
        return {index, caseId: fixture.id, status: 'failed',
          acceptanceEligible: false};
      }});
    assert.equal(result.assessment.status, 'incomplete');
    assert.equal(nativeCalibrations, 1);
    assert.equal(nativeSources, 1);
    assert.equal(nativePairs, 7);
    const record = JSON.parse(await readFile(join(outputDirectory,
      'case-00.json')) as unknown as string);
    assert.equal(record.host, 'native');
    assert.equal(record.experimentCondition, 'explicit-host');
    assert.equal(record.trainingAttempts.length, 1);
    assert.equal(record.trainingAttempts[0].profile, 'native-direct');
    assert.equal(record.pairs.length, 7);
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});


test('retired and implicit Host profiles are refused before starting a matrix', async () => {
  for (const productProfile of ['node-managed', 'native-eligible']) {
    await assert.rejects(runEquivalentMatrix({checkout,
      outputDirectory: '/private/tmp/unused-native-profile',
      productProfile}), /InvalidEquivalentMatrixRun/);
  }
});
