import {genericColdLatencyTargets, integer, requireValue, latencySummary, resourceSummary, assessPublicLatencySamples,
  digest, evidenceHash, outcome} from './operation-performance-sample-summary.mjs';
import {pythonReleaseLatencyLimits} from './python-release-latency-policy.mjs';
import type {PublicLatencySample} from './operation-performance-sample-summary.mjs';
import {calibrateSqliteComparisonProfile, sqliteSettingsComparison} from './operation-performance-sqlite-comparison.mjs';
import type {SqliteBaseline, SqliteResultStorageControl} from './operation-performance-sqlite-comparison.mjs';

type ComparisonProfile = ReturnType<typeof calibrateSqliteComparisonProfile>;
type Settings = Parameters<typeof sqliteSettingsComparison>[0];
type SqliteComparison = {
  baseline?: SqliteBaseline;
  profile?: ComparisonProfile;
  resultControl?: SqliteResultStorageControl;
};

type OperationTarget = {
  samples: number;
  p95Ms?: number;
  maxMs?: number;
  medianMs?: number;
  publicEndToEnd?: boolean;
  comparison?: string;
  diagnosticComparison?: ComparisonProfile['entries'][number];
  synchronizationComparison?: ReturnType<typeof sqliteSettingsComparison>;
  resultStorageComparison?: NonNullable<ComparisonProfile['resultStorage']>;
  resultStorageSynchronizationComparison?: ReturnType<typeof sqliteSettingsComparison>;
};

type LatencySample = PublicLatencySample & {
  cohortSha256: string;
  fixtureSha256: string;
  pid?: number;
  hostId?: string;
  stateId?: string;
};
type CalibrationInput = {
  operation: string;
  fixtureSha256: string;
  environmentSha256: string;
  profiled?: boolean;
  load?: string;
  stoppedEarly?: boolean;
  executableSha256?: string;
  expectedSha256?: string;
  comparisonSettings?: Settings;
  comparisonMatch?: unknown;
  resultStorageMatch?: {settings?: Settings};
};
type LatencySeries = CalibrationInput & {
  mode: string;
  samples: readonly LatencySample[];
  cohortSha256: string;
};

export const operationTargets: Readonly<Record<string, OperationTarget>> = Object.freeze({
  ...Object.fromEntries(['warm-select', 'warm-result', 'warm-status', 'warm-join',
    'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode'].map(operation => [operation,
    {samples: 100, comparison: 'local-sqlite', publicEndToEnd: true}])),
  'cold-existing': {samples: 30, publicEndToEnd: true, ...genericColdLatencyTargets['cold-existing']},
  'first-init': {samples: 30, publicEndToEnd: true, ...genericColdLatencyTargets['first-init']},
  'mock-workflow': {samples: 30, p95Ms: 5000},
});
for (const target of Object.values(operationTargets)) Object.freeze(target);
export const pythonColdNewRunTarget: OperationTarget = Object.freeze({samples: 30, publicEndToEnd: true,
  ...pythonReleaseLatencyLimits('cold-new-run')});

// Trend observations are not acceptance assessments. Three repetitions support
// median/max only; the final protocol's minimum continues to govern p95.
export function recordOperationMeasurements(series: Pick<LatencySeries, 'operation' | 'mode' | 'samples'>) {
  requireValue(series.mode === 'record-only', 'Explicit record-only mode required');
  const target = operationTargets[series.operation];
  requireValue(target && Object.hasOwn(operationTargets, series.operation), 'Unknown public operation');
  const summary = latencySummary(series.samples, target.samples);
  requireValue(series.samples.length === 3 && series.samples.every(row => row.completed === true && row.verified === true),
    'Record-only measurement requires three verified samples');
  const resources = resourceSummary(series.samples, target.samples);
  requireValue(resources.cpu.available && resources.rss.available, 'Record-only CPU/RSS measurements are missing');
  return {operation: series.operation, mode: series.mode, ...summary, resources, acceptanceAssessed: false};
}

export function calibratedLatencyTarget(series: CalibrationInput, comparison?: SqliteComparison) {
  const target = operationTargets[series.operation];
  requireValue(target && Object.hasOwn(operationTargets, series.operation), 'Unknown public operation');
  if (!target.comparison) return {target, missing: []};
  if (!comparison?.baseline || !comparison.profile) return {target, missing: ['measured fixed SQLite comparison profile']};
  const actual = calibrateSqliteComparisonProfile(comparison.baseline, comparison.resultControl);
  requireValue(evidenceHash(comparison.profile) === evidenceHash(actual), 'Comparison profile differs from fixed baseline-only policy');
  const entry = actual.entries.find(row => row.operation === series.operation);
  if (!entry) return {target, missing: ['matched SQLite operation comparator']};
  const storage = series.operation === 'warm-result' ? actual.resultStorage : undefined;
  const synchronizationComparison = sqliteSettingsComparison(series.comparisonSettings, actual.settings);
  const resultStorageSynchronizationComparison = storage
    ? sqliteSettingsComparison(series.resultStorageMatch?.settings, storage.conditions.settings) : undefined;
  const missing = storage ? ['required public work coverage outside the storage control']
    : ['matched minimum public essential-work comparator'];
  if (storage && (!resultStorageSynchronizationComparison!.matched ||
      evidenceHash({...series.resultStorageMatch, settings: storage.conditions.settings}) !== evidenceHash(storage.conditions))) {
    missing.push('actual Result key/body/group correspondence');
  }
  if (['warm-result', 'warm-status'].includes(series.operation)) missing.push('actual saved-row/key/durability comparator correspondence');
  if (actual.environmentSha256 !== series.environmentSha256 || actual.load !== series.load) missing.push('matched comparator environment/load');
  if (series.executableSha256 !== comparison.baseline.executableSha256) missing.push('matched comparator runtime executable');
  if (!synchronizationComparison.matched) missing.push('matched stated transaction/durability settings');
  if (entry.fixtureSha256 !== series.fixtureSha256 || series.expectedSha256 !== entry.expectedSha256) missing.push('matched public fixture/oracle');
  if (evidenceHash(series.comparisonMatch) !== evidenceHash(entry.conditions)) missing.push('matched data/indexes/materialization/preparation/durability conditions');
  // These measured engine/minimum-control limits are diagnostic history. They
  // become public acceptance limits only after the existing semantic Owner's
  // required transitions have a matched measured comparator.
  return {target: {...target, diagnosticComparison: entry, synchronizationComparison,
    ...(storage && resultStorageSynchronizationComparison ? {resultStorageComparison: storage, resultStorageSynchronizationComparison} : {})}, missing};
}

export function assessLatency(series: LatencySeries, comparison?: SqliteComparison) {
  requireValue(Object.hasOwn(operationTargets, series.operation), 'Unknown public operation');
  const calibration = calibratedLatencyTarget(series, comparison);
  return assessLatencyTarget(series, calibration.target, calibration.missing);
}

export function assessPythonOrdinaryLatency(series: LatencySeries, comparison?: SqliteComparison) {
  const publicLatencyLimits = pythonReleaseLatencyLimits(series.operation);
  if (series.operation === 'cold-new-run') {
    return assessLatencyTarget(series, pythonColdNewRunTarget, [], {publicLatencyLimits});
  }
  const calibration = calibratedLatencyTarget(series, comparison);
  return assessLatencyTarget(series, {...calibration.target, ...publicLatencyLimits}, calibration.missing, {publicLatencyLimits});
}

export function assessLatencyTarget(series: LatencySeries, target: OperationTarget, initialMissing: readonly string[] = [],
  {allowAdditionalSamples = false, publicLatencyLimits}: {allowAdditionalSamples?: boolean;
    publicLatencyLimits?: Parameters<typeof assessPublicLatencySamples>[3]} = {}) {
  requireValue(digest(series.cohortSha256) && digest(series.fixtureSha256) && digest(series.environmentSha256),
    'Exact cohort, fixture and environment identities are required');
  requireValue(['diagnostic', 'final'].includes(series.mode) && Array.isArray(series.samples), 'Invalid measurement mode');
  const failures = [], missing = [...initialMissing];
  const successful = [];
  const keys = new Set();
  for (const row of series.samples) {
    requireValue(integer(row.iteration) && !keys.has(row.iteration), 'Duplicate or invalid sample iteration');
    keys.add(row.iteration);
    requireValue(row.cohortSha256 === series.cohortSha256 && row.fixtureSha256 === series.fixtureSha256,
      'Mixed cohort or fixture samples');
    requireValue(integer(row.pid) && row.pid > 0 && typeof row.cpuScope === 'string' && row.cpuScope.length > 0,
      'Actual process and CPU scope are required');
    if (row.completed !== true || row.verified !== true) failures.push(`sample ${row.iteration}: public completion/oracle failed`);
    else successful.push(row);
  }
  // Validate failed samples too; errors cannot remove inconvenient durations.
  latencySummary(series.samples, target.samples);
  // Retain every raw duration, including a failed or slow original sample.
  // An oracle failure still fails independently; it cannot improve p95/max.
  const summary = latencySummary(series.samples, target.samples);
  const verifiedSummary = latencySummary(successful, target.samples);
  const resources = resourceSummary(series.samples, target.samples);
  if (series.mode !== 'final') missing.push('diagnostic only');
  if (series.profiled !== false) missing.push('uninstrumented latency samples');
  if (series.load !== 'isolated') missing.push('controlled isolated measurement');
  if (series.stoppedEarly) missing.push('measurement stopped early');
  const missingPopulation = allowAdditionalSamples
    ? verifiedSummary.count < target.samples
    : summary.count !== target.samples || verifiedSummary.count !== target.samples;
  if (missingPopulation) missing.push(`${target.samples} successful raw samples`);
  if (target.publicEndToEnd) {
    const actual = assessPublicLatencySamples(series.samples, target.samples, series.operation, publicLatencyLimits ?? target);
    failures.push(...actual.failures); missing.push(...actual.missing);
    if (!resources.cpu.available) missing.push('actual scoped CPU observations');
    if (!resources.rss.available) missing.push('actual scoped peak RSS observations');
  }
  if (series.operation.startsWith('warm') && successful.length > 0) {
    if (successful.some(row => typeof row.hostId !== 'string' || !row.hostId)) missing.push('explicit warm Host identity');
    else if (new Set(successful.map(row => row.hostId)).size !== 1 || new Set(successful.map(row => row.pid)).size !== 1) {
      failures.push('warm samples must use the same open Host and process');
    }
  }
  if (series.operation.startsWith('cold') && new Set(successful.map(row => row.pid)).size !== successful.length) {
    failures.push('cold samples must use distinct processes');
  }
  if (series.operation === 'first-init' && new Set(successful.map(row => row.stateId)).size !== successful.length) {
    failures.push('first initialization samples must use distinct state directories');
  }
  if (successful.some(row => typeof row.stateId !== 'string' || !row.stateId)) missing.push('explicit state identity');
  if (target.p95Ms !== undefined && summary.p95Ms !== null && summary.p95Ms > target.p95Ms) failures.push('p95 latency exceeds target');
  if (target.maxMs !== undefined && summary.maxMs !== null && summary.maxMs > target.maxMs) failures.push('maximum latency exceeds target');
  if (summary.count >= target.samples && target.medianMs !== undefined && summary.medianMs! > target.medianMs) {
    failures.push('median latency exceeds target');
  }
  const entry = target.diagnosticComparison;
  const diagnosticComparison = entry ? Object.fromEntries((['medianMs', 'p95Ms'] as const).map(key => [key, {
    publicMs: summary[key], engineMs: entry.engine[key],
    ratio: summary[key] === null || entry.engine[key] === 0 ? null : summary[key] / entry.engine[key]!,
    deltaMs: summary[key] === null ? null : summary[key] - entry.engine[key]!,
    diagnosticLimitMs: entry[key], publicAcceptance: 'unmatched',
  }])) : null;
  const storage = target.resultStorageComparison;
  const resultStorage = storage ? Object.fromEntries((['medianMs', 'p95Ms'] as const).map(key => [key, {
    publicMs: summary[key], storageControlMs: storage.summary[key],
    ratio: summary[key] === null || storage.summary[key] === 0 ? null : summary[key] / storage.summary[key]!,
    deltaMs: summary[key] === null ? null : summary[key] - storage.summary[key]!,
    diagnosticLimitMs: storage.diagnosticLimits[key], publicAcceptance: 'unmatched',
  }])) : null;
  return outcome(failures, missing, {operation: series.operation, target, summary, verifiedSummary, resources,
    diagnosticComparison, resultStorage});
}

type MeasuredOperationSample = PublicLatencySample & {
  iteration: number;
  stateId: string;
  pid: number;
  verified: boolean;
  completed: boolean;
  error?: string;
};

type OperationSampleOptions<Identity extends object> = {
  operation: string;
  mode: string;
  identity: Identity;
  stateId: string;
  execute: (iteration: number) => unknown;
  emit: (row: Identity & MeasuredOperationSample) => unknown;
  now?: () => bigint;
  cpu?: () => NodeJS.CpuUsage;
  pid?: number;
  targetP95Ms?: number;
};

// The callback must await the public operation AND verify materialized output.
// Timing hooks do not wrap product getters, authorization or cryptography.
export async function collectOperationSamples<Identity extends object>({operation, mode, identity, stateId, execute, emit,
  now = () => process.hrtime.bigint(), cpu = () => process.cpuUsage(), pid = process.pid, targetP95Ms}: OperationSampleOptions<Identity>) {
  // Cold/init measurements must come from actual child-process adapters with
  // their individual PID/state observations, never this warm-process clock.
  const target = operationTargets[operation];
  requireValue(target && Object.hasOwn(operationTargets, operation) && operation.startsWith('warm-') &&
    ['diagnostic', 'final', 'record-only'].includes(mode), 'This collector supports warm operations only');
  const count = mode === 'final' ? target.samples : 3;
  const samples: (Identity & MeasuredOperationSample)[] = [];
  let stopReason = null;
  for (let iteration = 0; iteration < count; iteration++) {
    const beforeCpu = cpu(), start = now();
    let verified = false, error;
    try { await execute(iteration); verified = true; } catch (failure) { error = String((failure as {message?: unknown} | null | undefined)?.message ?? failure); }
    const end = now(), wallNs = Number(end - start), afterCpu = cpu();
    const row = {...identity, iteration, stateId, pid, wallNs,
      cpuUserUs: afterCpu.user - beforeCpu.user, cpuSystemUs: afterCpu.system - beforeCpu.system,
      cpuScope: 'collector-process-only', completed: verified, verified,
      peakRssBytes: process.resourceUsage().maxRSS * 1024,
      rssScope: 'actual Node process high-water RSS, including prior setup/operations; not operation allocation',
      ...(verified ? {publicTiming: {kind: operation === 'warm-status' ? 'public-status' : 'public-result',
        startNs: Number(start), observedNs: Number(end), endNs: Number(end)}} : {}),
      ...(error ? {error} : {})};
    latencySummary([row], target.samples);
    samples.push(row);
    await emit(row);
    // An obvious slow sample stops expensive preparation. It is retained as a
    // diagnostic; it cannot be turned into a final p95 or a successful gate.
    // A missing comparison never supplies a pass. Retain the existing 100 ms
    // unprofiled early-stop budget solely to avoid repeating an expensive diagnostic.
    const stopMs = targetP95Ms === undefined ? 100 : targetP95Ms * 10;
    requireValue(Number.isFinite(stopMs) && stopMs > 0, 'Invalid diagnostic stop budget');
    if (!verified || (mode === 'diagnostic' && wallNs / 1e6 >= stopMs)) {
      stopReason = verified ? 'slow diagnostic; final distribution not measured' : 'public functional failure';
      break;
    }
  }
  return {samples, stoppedEarly: samples.length < count || stopReason !== null, stopReason};
}
