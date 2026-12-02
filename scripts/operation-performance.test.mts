import assert from 'node:assert/strict';
import test from 'node:test';
import {execFileSync, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync, rmSync, symlinkSync} from 'node:fs';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {operationTargets, latencySummary, assessLatency as rawAssessLatency, calibrateSqliteComparisonProfile, calibratedLatencyTarget, assessStructure, assessHistory,
  recordOperationMeasurements, assessChunks, assessBoundaries, boundaryExpectations, collectOperationSamples, assessPerformanceEvidence, assessNativeOperations} from './operation-performance.mjs';

import {assessPythonSavedReopenEvidence, assessPythonSeededColdEvidence, verifyRetainedPythonSeededCold}
  from './operation-performance-python-seeded-cold.mjs';
import {assessPythonDiagnostics} from './operation-performance-python-diagnostics.mjs';
import {pythonSqliteProfile} from './operation-performance-python-sqlite-profile.mjs';
import {pythonCancellationPhaseFiles, verifyPythonCancellationPhases} from './python-performance-artifact.mjs';
import {syntheticSQLiteBaseline} from './fixtures/operation-performance-comparison.mjs';
type OperationSeries = Parameters<typeof rawAssessLatency>[0];
type FixtureSample = ReturnType<typeof series>['samples'][number];
type HistoryObservation = {size: number; operation?: string; fixtureSha256?: string; supported?: boolean; reason?: string;
  [field: string]: unknown;
  databaseReads?: number; unrelatedRunRows?: number; unrelatedEffectRows?: number;
  targetRowsRead?: number;
};
type ChunkObservation = Parameters<typeof assessChunks>[0][number] & {hostCalls?: number};
type BoundaryObservation = {case: string; [feature: string]: unknown};
type NativeReportDraft = Omit<NativeFixture, 'firstQuery'> & {firstQuery?: NativeSample};
type PythonRetentionInput = Parameters<typeof verifyRetainedPythonSeededCold>[0];
type PythonRetention = Omit<PythonRetentionInput, 'measurementReports'> &
  {measurementReports: {-readonly [Name in keyof PythonRetentionInput['measurementReports']]:
    PythonRetentionInput['measurementReports'][Name]} & Record<string, string>};
type PythonWheelProducer = {platform: string; artifactId: string; artifactDigest: string};
type SqliteProfileBundle = readonly [object, object, object, object];
type CollectedSample = Parameters<Parameters<typeof collectOperationSamples>[0]['emit']>[0] & {error?: string};
type FullCheck = {
  kind: string; fact?: string; revision?: string | number; required?: boolean; fullCalls?: number;
  accountConfigurationCid?: string; policyRevision?: string; tuple?: Record<string, string | null>;
  frame?: string; epoch?: string; entriesIncludingCacheHits?: number;
};
type StructureObservation = {operations: {accountEvaluations: {fullCalls: number; revision?: string | number;
  traceContexts?: {run?: string | null; target?: string | null}[]}[]; activity: Record<string, number>; incompleteAttribution: string[]; fullCallsByKind: Record<string, number>}[]};
type ExecFailure = Error & {status: number; stdout: Buffer; stderr: Buffer};
type NativeCommand = {pid: number; code: number; wallNs: number; cwd: string; args: string[]; stdout?: string};
type NativeSample = {
  pid: number; publicOperationId: string; stateId: string; fixtureSha256?: string;
  publicRunId?: string; runRefSha256?: string; resultRefSha256?: string;
  expectedSha256?: string; actualSha256?: string; querySha256?: string;
  queryPath?: string; queryFileSha256?: string; outputPath?: string; command?: NativeCommand;
  publicResponse?: {run: {run_id: string; status: string}; delivery_status: string;
    deliveries: {run_id: string; status: string; request: {result: string; result_cid: string; format: string; path: string}}[]};
  [key: string]: unknown;
};
type PythonManifest = {source_sha: string; core_abi: number; platform: 'linux-x64' | 'darwin-arm64'; package_version: string;
  module_sha256: string; image_sha256: string; wheels: ReturnType<typeof ordinaryReleaseWheels>};
type InterpreterIdentity = {python: string; pythonExecutableSha256?: string} & Record<string, unknown>;
type WheelConsumer = {venv?: string; sitePackages?: string; interpreterIdentity: InterpreterIdentity} & Record<string, unknown>;
type OriginalArtifact = (member: string, value: unknown) => string;
type PythonRunReference = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type PythonColdOperation = 'first-init' | 'cold-existing' | 'cold-new-run';
type NativeFixture = {
  firstQuery: NativeSample; latency: {samples: NativeSample[]; [key: string]: unknown}[];
  functional: {rows: {operation: string; fixtureSha256: string; completed: boolean; expectedSha256: string; actualSha256: string}[]};
  initialization: {pid?: number; code: number; wallNs: number}; installedPayloadsUnchanged?: boolean;
  publicCallAttempts: {init: number; run: number; result: number};
  packageFailure: string | null; firstFailure?: {message: string};
};

const baseline = syntheticSQLiteBaseline();
const comparison = {baseline, profile: calibrateSqliteComparisonProfile(baseline)};
const assessLatency = (value: OperationSeries) => rawAssessLatency(value, comparison);
// Synthetic evidence exercises the acceptance oracle, never product latency.
const cohort = 'a'.repeat(64), fixture = 'b'.repeat(64), environment = comparison.profile.environmentSha256, protocol = 'e'.repeat(64);
function series(operation = 'warm-select', count = operationTargets[operation].samples, ms = 4) {
  const entry = comparison.profile.entries.find(row => row.operation === operation);
  const fixtureIdentity = entry?.fixtureSha256 ?? fixture;
  return {operation, mode: 'final', cohortSha256: cohort, fixtureSha256: fixtureIdentity,
    ...(entry ? {expectedSha256: entry.expectedSha256, comparisonMatch: structuredClone(entry.conditions),
      executableSha256: baseline.executableSha256, comparisonSettings: structuredClone(baseline.settings)} : {}),
    environmentSha256: environment, historyProtocolSha256: protocol, profiled: false, load: 'isolated', samples: Array.from({length: count}, (_, iteration) => ({
      iteration, cohortSha256: cohort, fixtureSha256: fixtureIdentity, wallNs: ms * 1e6,
      cpuUserUs: 1000, cpuSystemUs: 200, cpuScope: 'measured-process', pid: 1, hostId: 'host1', stateId: 'state1',
      peakRssBytes: 1024, rssScope: 'synthetic oracle RSS',
      publicTiming: operation.startsWith('warm-')
        ? {kind: operation === 'warm-status' ? 'public-status' : 'public-result', startNs: 1, observedNs: 2, endNs: 3}
        : {kind: 'process-result-close', startNs: 1, observedNs: 2, closeStartNs: 3, closeEndNs: 4, endNs: 5},
      completed: true, verified: true,
    }))};
}
function publicOperation(operation = 'warm-result', id = 'public-call-1') {
  const fullChecks: FullCheck[] = ['physical-validation', 'current-validation', 'row-admission', 'decode',
    'parse', 'mac', 'hash', 'scope-digest', 'configuration-inventory'].map(kind => ({
      kind, fact: 'original-row', revision: 7, required: true, fullCalls: 1}));
  for (const resource of ['run', 'result/main']) fullChecks.push({kind: 'account-evaluation',
    fact: 'original-account', revision: 'observed-row-7', required: true, fullCalls: 1,
    accountConfigurationCid: 'sha256:' + '1'.repeat(64), policyRevision: 'actual-policy-7',
    tuple: {subject: 'local-reviewer', connection: 'configured-a', operation: 'read', resource,
      run: 'original-run', target: null, authorityScope: 'original-authority'}});
  return {id, operation, complete: true, overflow: false, unrelatedRunRows: 0, unrelatedEffectRows: 0,
    fullChecks, fullTotals: {'physical-validation': 1, 'current-validation': 1, 'account-evaluation': 2,
      'row-admission': 1, decode: 1, parse: 1, mac: 1, hash: 1, 'scope-digest': 1, 'configuration-inventory': 1},
    activity: {materialGetterCalls: 7, materialCacheHits: 6, decodeCalls: 1,
      databaseReads: 3, sqlPrepares: 4}, unchangedStatus: true, statusWrites: 0, revisionBefore: 7, revisionAfter: 7} as {id: string; operation: string; complete: boolean; overflow: boolean; unrelatedRunRows?: number; unrelatedEffectRows?: number;
    fullChecks: FullCheck[]; fullTotals: Record<string, number>; activity: Record<string, number>; unchangedStatus: boolean;
    statusWrites: number; revisionBefore: number; revisionAfter: number; authorityScope?: string};
}
const histories = (): HistoryObservation[] => Object.keys(operationTargets).filter(operation => operation.startsWith('warm-'))
  .flatMap(operation => [1, 10, 100, 1000].map(size => ({operation, size, supported: true, fixtureSha256: fixture,
  targetRowsRead: 3, databaseReads: 3, sqlPrepares: 4, materialGetterCalls: 7, materialCacheHits: 6,
  fullPhysicalValidations: 1, fullCurrentValidations: 1, fullRowAdmissions: 3, decodeCalls: 3,
  fullParses: 1, fullMacValidations: 3, fullHashValidations: 3, fullScopeDigests: 1,
  fullConfigurationInventories: 1, fullAccountEvaluations: 1, unrelatedRunRows: 0, unrelatedEffectRows: 0})));
const chunks = (): ChunkObservation[] => [1024, 16384, 262144].map(bytes => ({bytes, chunkBytes: 16384,
  chunks: Math.ceil(bytes / 16384), rows: 1, boundaries: 3, hostCalls: Math.ceil(bytes / 16384) + 4,
  scalarByteCalls: 0, complete: true, overflow: false}));

test('uses nearest-rank p95 and ordinary median from every raw sample', () => {
  const rows = Array.from({length: 100}, (_, n) => ({wallNs: (n + 1) * 1e6, cpuUserUs: 0, cpuSystemUs: 0}));
  assert.deepEqual(latencySummary(rows, 100), {count: 100, medianMs: 50.5, p95Ms: 95,
    maxMs: 100, quantile: 'nearest-rank', minimum: 100});
});
test('one successful sample has no acceptance p95', () => {
  const result = assessLatency(series('warm-select', 1));
  assert.equal(result.status, 'incomplete'); assert.equal(result.summary.p95Ms, null);
});
test('diagnostic SQLite limits never become unmatched public SDK thresholds', () => {
  assert.equal(assessLatency(series('warm-select', 100, 6)).status, 'incomplete');
  assert.equal(assessLatency(series('warm-select', 100, 968)).status, 'failed');
  assert.equal(rawAssessLatency(series()).status, 'incomplete');
  assert.equal(assessLatency(series('warm-decimal-sum')).status, 'incomplete');
  assert.equal(assessLatency(series('warm-result')).status, 'incomplete');
});
test('comparison retains public total, ratio and absolute delta without a false acceptance', () => {
  const value = series('warm-join', 100, 9);
  const result = assessLatency(value);
  assert.equal(result.status, 'incomplete');
  assert.deepEqual(result.diagnosticComparison!.medianMs, {publicMs: 9, engineMs: 2,
    ratio: 4.5, deltaMs: 7, diagnosticLimitMs: 9, publicAcceptance: 'unmatched'});
  assert.equal(result.target.p95Ms, 200);
});
test('a diagnostic or profiled/loaded run cannot become final acceptance', () => {
  for (const patch of [{mode: 'diagnostic'}, {profiled: true}, {load: 'concurrent'}, {stoppedEarly: true}]) {
    assert.equal(assessLatency({...series(), ...patch}).status, 'incomplete');
  }
});
test('functional failures are retained, not filtered into a faster passed population', () => {
  const rows = series(); rows.samples[40].verified = false;
  const result = assessLatency(rows); assert.equal(result.status, 'failed');
  assert.equal(result.summary.count, 100); assert.equal(result.summary.p95Ms, 4);
  assert.equal(result.verifiedSummary.count, 99); assert.equal(result.verifiedSummary.p95Ms, null);
});
test('rejects mixed artifacts, fixtures, duplicate samples and impossible durations', () => {
  for (const mutate of [(r: FixtureSample) => {r.cohortSha256 = 'd'.repeat(64);}, (r: FixtureSample) => {r.fixtureSha256 = cohort;},
    (r: FixtureSample) => {r.iteration = 0;}, (r: FixtureSample) => {r.wallNs = NaN;}, (r: FixtureSample) => {r.cpuUserUs = -1;}]) {
    const rows = series(); mutate(rows.samples[1]); assert.throws(() => assessLatency(rows));
  }
});
test('warm Host identity and cold process boundaries are different requirements', () => {
  const warm = series(); warm.samples[1].hostId = 'reopened';
  assert.equal(assessLatency(warm).status, 'failed');
  const cold = series('cold-existing', 30, 200);
  assert.equal(assessLatency(cold).status, 'failed');
  cold.samples.forEach((r, n) => {r.pid = n + 1;});
  assert.equal(assessLatency(cold).status, 'passed');
  cold.samples.pop(); assert.equal(assessLatency(cold).status, 'incomplete');
});
test('first-init requires independent states, not thirty opens of existing state', () => {
  const rows = series('first-init', 30, 200); assert.equal(assessLatency(rows).status, 'failed');
  rows.samples.forEach((r, n) => {r.stateId = `fresh${n}`;}); assert.equal(assessLatency(rows).status, 'passed');
});
test('missing counters are incomplete and not silently zero', () => {
  assert.equal(assessStructure({operations: []}).status, 'incomplete');
  assert.equal(assessStructure({frames: [{id: 'getter'}, {id: 'await'}]}).status, 'incomplete');
  const row = publicOperation(); delete row.unrelatedEffectRows;
  assert.equal(assessStructure({operations: [row]}).status, 'incomplete');
  const combined = publicOperation(); delete combined.fullChecks[0].fullCalls;
  combined.fullChecks[0].entriesIncludingCacheHits = 1;
  assert.equal(assessStructure({operations: [combined]}).status, 'incomplete');
  const absent = publicOperation(); delete absent.fullTotals['physical-validation'];
  assert.equal(assessStructure({operations: [absent]}).status, 'incomplete');
});
test('each required unchanged fact runs once across the whole public operation', () => {
  assert.equal(assessStructure({operations: [publicOperation()]}).status, 'passed');
  for (const check of publicOperation().fullChecks) {
    const row = publicOperation(); row.fullChecks.push({...check, frame: 'internal-helper', epoch: 'after-await'});
    assert.equal(assessStructure({operations: [row]}).status, 'failed', check.kind);
  }
});
test('an Account getter alias cannot split the same subject/permission/resource/Run/target', () => {
  const row = publicOperation(), check = row.fullChecks.find(value => value.kind === 'account-evaluation')!;
  row.fullChecks.push({...check, fact: 'renamed-helper-or-cache-eviction'});
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
});
test('raw Account evaluation cannot reset its budget when incidental Run, target or row context changes', () => {
  const row = publicOperation(), original = row.fullChecks.find(check => check.kind === 'account-evaluation')!;
  original.tuple = {...original.tuple, run: null, target: null};
  row.fullChecks.push({...original, revision: 'newly-discovered-run-row-8',
    tuple: {...original.tuple, run: 'discovered-run', target: 'discovered-target'}});
  row.fullTotals['account-evaluation'] = 3;
  const result = assessStructure({operations: [row]}) as ReturnType<typeof assessStructure> & StructureObservation;
  assert.equal(result.status, 'failed');
  const duplicate = (result as ReturnType<typeof assessStructure> & StructureObservation).operations[0].accountEvaluations.find(check => check.fullCalls === 2);
  assert.deepEqual(duplicate!.traceContexts!.map(value => [value.run, value.target]),
    [[null, null], ['discovered-run', 'discovered-target']]);
  assert.equal(duplicate!.revision, 'actual-policy-7');
  row.fullChecks.filter(check => check.kind === 'account-evaluation').forEach(check => {delete check.policyRevision;});
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
});
test('raw Account material and policy snapshots remain distinct while target-bound facts keep their own identity', () => {
  for (const changed of [{policyRevision: 'actual-policy-8'}, {accountConfigurationCid: 'sha256:' + '3'.repeat(64)}]) {
    const row = publicOperation(), original = row.fullChecks.find(check => check.kind === 'account-evaluation')!;
    row.fullChecks.push({...original, ...changed});
    row.fullTotals['account-evaluation'] = 3;
    assert.equal(assessStructure({operations: [row]}).status, 'passed');
  }
  const row = publicOperation(), current = row.fullChecks.find(check => check.kind === 'current-validation')!;
  row.fullChecks.push({...current, fact: 'different-original-bound-Run-and-target'});
  row.fullTotals['current-validation'] = 2;
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  const accounts = row.fullChecks.filter(check => check.kind === 'account-evaluation')!;
  accounts.forEach(check => {delete check.policyRevision; delete check.fact; delete check.revision;});
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  delete accounts[0].accountConfigurationCid;
  assert.equal(assessStructure({operations: [row]}).status, 'incomplete');
});
test('raw Account optional revision metadata cannot split the same evaluator inputs into passing budgets', () => {
  const row = publicOperation(), original = row.fullChecks.find(check => check.kind === 'account-evaluation')!;
  const missingRevision = {...original}; delete missingRevision.policyRevision;
  row.fullChecks.push(missingRevision); row.fullTotals['account-evaluation'] = 3;
  const result = assessStructure({operations: [row]}) as ReturnType<typeof assessStructure> & StructureObservation;
  assert.equal(result.status, 'incomplete');
  assert(result.missing.some(reason => reason.includes('consistent actual Account policy revision attribution')));
  assert(result.operations[0].incompleteAttribution.includes('account-evaluation'));
});
test('Account connections remain distinct while private frames cannot split one connection permission', () => {
  const row = publicOperation(), original = row.fullChecks.find(check => check.kind === 'account-evaluation')!;
  row.fullChecks = row.fullChecks.filter(check => check.kind !== 'account-evaluation');
  row.fullChecks.push(original, {...original, tuple: {...original.tuple, connection: 'configured-b'}});
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  row.fullChecks.push({...original, fact: 'another-private-getter', frame: 'after-trusted-read'});
  row.fullTotals['account-evaluation'] = 3;
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
  const absent = publicOperation(); delete absent.fullChecks.find(check => check.kind === 'account-evaluation')!.tuple!.connection;
  assert.throws(() => assessStructure({operations: [absent]}), /exact subject\/connection/u);
});
test('Account authority scopes are explicit or inherited only from the fixed public operation', () => {
  const row = publicOperation();
  const original = row.fullChecks.find(check => check.kind === 'account-evaluation')!;
  row.fullChecks.push({...original, tuple: {...original.tuple, authorityScope: 'other-authority'}});
  row.fullTotals['account-evaluation'] = 3;
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  const fixed = publicOperation(); fixed.authorityScope = 'original-authority';
  fixed.fullChecks.filter(check => check.kind === 'account-evaluation').forEach(check => {delete check.tuple!.authorityScope;});
  assert.equal(assessStructure({operations: [fixed]}).status, 'passed');
  fixed.fullChecks.find(check => check.kind === 'account-evaluation')!.tuple!.authorityScope = 'other-authority';
  assert.throws(() => assessStructure({operations: [fixed]}), /differs from the fixed public operation/u);
  delete row.fullChecks.find(check => check.kind === 'account-evaluation')!.tuple!.authorityScope;
  assert.throws(() => assessStructure({operations: [row]}), /actual authority scope/u);
});
test('pure fact work runs zero heavy checks, without manufacturing an admission', () => {
  const row = publicOperation(); row.fullChecks.forEach(check => {check.required = false; check.fullCalls = 0;});
  Object.keys(row.fullTotals).forEach(kind => {row.fullTotals[kind] = 0;});
  row.activity.decodeCalls = 0;
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  assert.equal(assessStructure({operations: [{...row, fullChecks: []}]}).status, 'passed');
  row.fullChecks[0].fullCalls = 1;
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
});
test('material getters and cache hits are separate from full validation and actual decodes', () => {
  const row = publicOperation(); row.activity = {...row.activity, materialGetterCalls: 100, materialCacheHits: 99,
    databaseReads: 20, sqlPrepares: 30};
  row.fullChecks.push({...row.fullChecks[0], fullCalls: 0});
  const result = assessStructure({operations: [row]}) as ReturnType<typeof assessStructure> & StructureObservation;
  assert.equal(result.status, 'passed');
  assert.equal(result.operations[0].fullCallsByKind['physical-validation'], 1);
  assert.equal(result.operations[0].activity.decodeCalls, 1);
  row.activity.materialCacheHits = 101;
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
});
test('decode calls cannot be hidden in DB reads or attributed only to cache entries', () => {
  const row = publicOperation(); row.activity.decodeCalls = 2;
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
  row.fullChecks = row.fullChecks.filter(check => check.kind !== 'decode');
  row.activity.decodeCalls = 1;
  assert.equal(assessStructure({operations: [row]}).status, 'incomplete');
  delete row.activity.sqlPrepares;
  assert.equal(assessStructure({operations: [row]}).status, 'incomplete');
});
test('distinct permissions and changed relevant revisions are not collapsed into one Allow', () => {
  const row = publicOperation();
  const auth = row.fullChecks.filter(check => check.kind === 'account-evaluation')!;
  assert.deepEqual(auth.map(check => check.tuple!.resource), ['run', 'result/main']);
  row.fullChecks.push({...auth[0], policyRevision: 'actual-policy-8'});
  row.fullTotals['account-evaluation'] = 3;
  assert.equal(assessStructure({operations: [row]}).status, 'passed');
  const second = publicOperation('warm-result', 'public-call-2');
  second.fullChecks.find(check => check.kind === 'account-evaluation')!.fullCalls = 0;
  assert.equal(assessStructure({operations: [publicOperation(), second]}).status, 'failed');
  assert.throws(() => assessStructure({operations: [publicOperation(), publicOperation()]}), /public-operation identity/u);
});
test('Account tuple coverage and full count overflow cannot be replaced by frame identities', () => {
  const row = publicOperation(); delete row.fullChecks.find(check => check.kind === 'account-evaluation')!.tuple!.target;
  assert.throws(() => assessStructure({operations: [row]}), /exact subject/u);
  const huge = publicOperation(); huge.fullChecks[0].fullCalls = Number.MAX_SAFE_INTEGER;
  huge.fullChecks.push({...huge.fullChecks[0]});
  assert.throws(() => assessStructure({operations: [huge]}), /count overflow/u);
});
test('unrelated Run/Effect reads, counter overflow and invented zero admissions refuse', () => {
  for (const key of ['unrelatedRunRows', 'unrelatedEffectRows'] as const) {
    assert.equal(assessStructure({operations: [{...publicOperation(), [key]: 1}]}).status, 'failed');
  }
  assert.equal(assessStructure({operations: [{...publicOperation(), overflow: true}]}).status, 'incomplete');
  const row = publicOperation(); row.fullChecks.find(check => check.kind === 'row-admission')!.fullCalls = 0;
  assert.equal(assessStructure({operations: [row]}).status, 'failed');
});
test('unchanged status cannot create a durable write or logical revision', () => {
  for (const patch of [{statusWrites: 1}, {revisionAfter: 8}]) {
    assert.equal(assessStructure({operations: [{...publicOperation('warm-status'), ...patch}]}).status, 'failed');
  }
});
test('history gate compares identical targets and bounded supported history', () => {
  assert.equal(assessHistory(histories()).status, 'passed');
  const rows = histories(); rows[3].targetRowsRead = 1000;
  assert.equal(assessHistory(rows).status, 'failed');
  rows[3] = {size: 1000, supported: false, reason: 'existing supported bound'};
  assert.equal(assessHistory(rows).status, 'incomplete');
  assert.equal(assessHistory(rows.slice(0, 3)).status, 'incomplete');
});
test('history fixture changes and unrelated-row scans cannot hide behind latency', () => {
  for (const patch of [{fixtureSha256: cohort}, {unrelatedRunRows: 1}, {fullHashValidations: 1000}, {databaseReads: 1000}, {sqlPrepares: 1000}]) {
    const rows = histories(); Object.assign(rows[2], patch); assert.equal(assessHistory(rows).status, 'failed');
  }
});
test('history coverage requires new-query and saved-read operations independently', () => {
  const rows = histories();
  assert.equal(assessHistory(rows).status, 'passed');
  const saved = rows.filter(row => ['warm-result', 'warm-status'].includes(row.operation as string));
  const partial = assessHistory(saved);
  assert.equal(partial.status, 'incomplete');
  for (const size of [1, 10, 100, 1000]) assert(partial.missing.includes(`history warm-select ${size}`));
  const legacy = rows.filter(row => row.operation === 'warm-result').map(({operation, ...row}) => row);
  assert.equal(assessHistory(legacy).status, 'incomplete');
  const changed = histories();
  // Different operations may legitimately read different target rows. Each
  // operation must remain independent of its own unrelated-history size.
  changed.filter(row => row.operation === 'warm-select').forEach(row => {
    row.fixtureSha256 = cohort; row.databaseReads = 9;
  });
  assert.equal(assessHistory(changed).status, 'passed');
  for (const key of ['unrelatedRunRows', 'unrelatedEffectRows']) {
    const failed = histories();
    failed.find(row => row.operation === 'warm-select' && row.size === 1000)![key] = 1;
    assert.equal(assessHistory(failed).status, 'failed');
  }
  assert.throws(() => assessHistory([...rows, rows[0]]), /Duplicate/u);
  assert.throws(() => assessHistory([{...rows[0], operation: 'unattributed-helper'}]), /public operation/u);
});
test('bulk transfer gates scale by actual bounded chunks, never bytes', () => {
  assert.equal(assessChunks(chunks()).status, 'passed');
  for (const patch of [{scalarByteCalls: 262144}, {chunks: 262144}, {hostCalls: 262144}, {boundaries: 262144}]) {
    const rows = chunks(); Object.assign(rows[2], patch); assert.equal(assessChunks(rows).status, 'failed');
  }
  const rows = chunks(); delete rows[2].hostCalls; assert.equal(assessChunks(rows).status, 'incomplete');
});
test('boundary gate keeps current Deny, used-row tamper, Unknown and no resend', () => {
  const rows: BoundaryObservation[] = Object.entries(boundaryExpectations).map(([name, expected]) => ({case: name, ...expected}));
  assert.equal(assessBoundaries(rows).status, 'passed');
  for (const [name, key, value] of [['deny-before-operation', 'sends', 1], ['used-row-tamper', 'outcome', 'succeeded'],
    ['commit-unknown', 'outcome', 'succeeded'], ['send-reply-lost', 'blindResends', 1],
    ['unrelated-row-corruption', 'targetUnrelatedRows', 1], ['unrelated-row-corruption', 'explicitIntegrityDetected', false]] as const) {
    const changed = structuredClone(rows); changed.find(row => row.case === name)![key] = value;
    assert.equal(assessBoundaries(changed).status, 'failed', name);
  }
  assert.equal(assessBoundaries(rows.slice(1)).status, 'incomplete');
});
test('collector awaits materialized completion and stops an obvious slow diagnostic', async () => {
  const emitted: CollectedSample[] = []; let calls = 0, clock = 0n;
  const result = await collectOperationSamples({operation: 'warm-select', mode: 'diagnostic',
    identity: {cohortSha256: cohort, fixtureSha256: fixture, hostId: 'one'}, stateId: 'dedicated',
    now: () => clock, cpu: () => ({user: calls, system: 0}),
    execute: async () => {await Promise.resolve(); calls++; clock += 1_000_000_000n;},
    emit: row => {emitted.push(row);}});
  assert.equal(calls, 1); assert.equal(emitted[0].wallNs, 1e9);
  assert.equal(result.stoppedEarly, true); assert.match(result.stopReason!, /slow diagnostic/u);
});
test('collector retains first functional error without retry', async () => {
  let calls = 0; const rows: CollectedSample[] = [];
  const result = await collectOperationSamples({operation: 'warm-result', mode: 'final',
    identity: {cohortSha256: cohort, fixtureSha256: fixture}, stateId: 'dedicated', now: () => 0n,
    cpu: () => ({user: 0, system: 0}), execute: () => {calls++; throw new Error('Unknown; no resend');},
    emit: row => {rows.push(row);}});
  assert.equal(calls, 1); assert.equal(rows[0].verified, false); assert.match(rows[0].error!, /Unknown/u);
  assert.equal(result.stoppedEarly, true);
});
test('a partial packet is incomplete; different runtime cohorts cannot be combined', () => {
  const report = {sourceSha: 'd'.repeat(40), cohortSha256: cohort, environmentSha256: environment,
    historyProtocolSha256: protocol, latency: [series()]};
  assert.equal(assessPerformanceEvidence(report).status, 'incomplete');
  assert.throws(() => assessPerformanceEvidence({...report, structure: {cohortSha256: fixture, operations: [publicOperation()]}}));
  assert.throws(() => assessPerformanceEvidence({...report, latency: [series(), series()]}));
});
test('warm collector cannot manufacture cold child PID or first-init state samples', async () => {
  for (const operation of ['cold-existing', 'first-init']) {
    await assert.rejects(collectOperationSamples({operation, mode: 'final', execute: () => assert.fail('must not execute')} as Partial<Parameters<typeof collectOperationSamples>[0]> as Parameters<typeof collectOperationSamples>[0]), /warm operations only/u);
  }
});
test('full composition binds functional, latency, structural and faults to one cohort/environment/protocol', () => {
  const identity = {cohortSha256: cohort, environmentSha256: environment, historyProtocolSha256: protocol};
  const latency = Object.keys(operationTargets).map(operation => {
    const value = series(operation, undefined, operation.startsWith('warm') ? 4 : 100);
    if (operation === 'cold-existing') value.samples.forEach((r, n) => {r.pid = n + 1;});
    if (operation === 'first-init') value.samples.forEach((r, n) => {r.stateId = `new${n}`;});
    return value;
  });
  const report = {sourceSha: 'd'.repeat(40), ...identity, latency, comparison,
    functional: {...identity, rows: Object.keys(operationTargets).map(operation => ({operation,
      completed: true, expectedSha256: fixture, actualSha256: fixture}))},
    structure: {...identity, operations: Object.keys(operationTargets).map(operation => publicOperation(operation, operation))}, history: {...identity, rows: histories()},
    chunks: {...identity, rows: chunks()}, boundaries: {...identity,
      rows: Object.entries(boundaryExpectations).map(([name, expected]) => ({case: name, ...expected}))}};
  assert.equal(assessPerformanceEvidence(report).status, 'incomplete');
  assert(assessPerformanceEvidence(report).missing.some(value => value.includes('matched SQLite operation comparator')));
  const partialWork = structuredClone(report); partialWork.structure.operations.pop();
  assert.equal(assessPerformanceEvidence(partialWork).status, 'incomplete');
  for (const section of ['functional', 'structure', 'history', 'chunks', 'boundaries'] as const) {
    for (const key of ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const) {
      const changed = structuredClone(report); changed[section][key] = 'f'.repeat(64);
      assert.throws(() => assessPerformanceEvidence(changed), section + key);
    }
  }
  const changed = structuredClone(report); changed.functional.rows[0].actualSha256 = cohort;
  assert.equal(assessPerformanceEvidence(changed).status, 'failed');
  changed.latency[0].profiled = true;
  assert(assessPerformanceEvidence(changed).missing.some(value => value.includes('uninstrumented')));
});
test('CLI returns nonzero for incomplete evidence and distinguishes malformed cohort data', t => {
  const dir = mkdtempSync(join(tmpdir(), 'actql-performance-cli-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  const path = join(dir, 'report.json');
  const report = {sourceSha: 'd'.repeat(40), cohortSha256: cohort, environmentSha256: environment,
    historyProtocolSha256: protocol, latency: [series('warm-select', 1)]};
  writeFileSync(path, JSON.stringify(report));
  let incomplete: ExecFailure | undefined;
  try { execFileSync(process.execPath, [new URL('./operation-performance.mjs', import.meta.url).pathname, '--input', path], {stdio: 'pipe'}); }
  catch (error) { incomplete = error as ExecFailure; }
  assert.equal(incomplete!.status, 1); assert.equal(JSON.parse(incomplete!.stdout as unknown as string).status, 'incomplete');
  report.latency[0].environmentSha256 = cohort; writeFileSync(path, JSON.stringify(report));
  let malformed: ExecFailure | undefined;
  try { execFileSync(process.execPath, [new URL('./operation-performance.mjs', import.meta.url).pathname, '--input', path], {stdio: 'pipe'}); }
  catch (error) { malformed = error as ExecFailure; }
  assert.equal(malformed!.status, 2); assert.match(malformed!.stderr.toString(), /environment or history protocol/u);
});
test('exported criteria are immutable and inherited object properties are not operations', () => {
  assert.throws(() => { operationTargets['warm-select'].comparison = 'fixed-200ms'; });
  assert.throws(() => { (boundaryExpectations['commit-unknown'] as {outcome: string}).outcome = 'succeeded'; });
  assert.throws(() => assessLatency({...series(), operation: 'toString'}), /Unknown public operation/u);
});


const nativeHash = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
function nativeReport(count = 100, ms = 80) {
  const mode = count === 100 ? 'final' : 'diagnostic';
  const environment = {platform: 'synthetic-native-process'};
  const protocol = {selection: 'native-operations', mode, samplesPerOperation: count,
    firstQuery: {text: 'SELECT 0 AS id', expected: [{id: 0}]},
    queries: Array.from({length: count}, (_, index) => ({text: `SELECT ${index + 1} AS id`, expected: [{id: index + 1}]}))};
  const binding = {cohortSha256: cohort, environmentSha256: nativeHash(environment), historyProtocolSha256: nativeHash(protocol)};
  const report = {sourceSha: 'a'.repeat(40), ...binding, selection: 'native-operations', executionPath: 'native-cli',
    mode, environment, historyProtocol: protocol, initialization: {pid: 1, code: 0, wallNs: 1000000},
    cleanup: {closed: true}, packageFailure: null, installedPayloadsUnchanged: true,
    publicCallAttempts: {init: 1, run: count + 1, result: count}, latency: [], functional: {...binding, rows: []}} as NativeReportDraft;
  report.firstQuery = {pid: 2, publicOperationId: 'first', stateId: '/synthetic/project', publicRunId: 'run-0',
    completed: true, verified: true, command: {pid: 2, code: 0, wallNs: 1000000, cwd: '/synthetic/project',
      args: ['run', 'first.aql', '--output', 'first.jsonl', '--json']},
    wallNs: 2000000, childWallNs: 1000000, querySha256: nativeHash('SELECT 0 AS id'), expectedSha256: nativeHash([{id: 0}]), actualSha256: nativeHash([{id: 0}])};
  report.firstQuery.queryPath = '/synthetic/project/first.aql';
  report.firstQuery.queryFileSha256 = createHash('sha256').update('SELECT 0 AS id;\n').digest('hex');
  report.firstQuery.outputPath = '/synthetic/project/first.jsonl';
  report.firstQuery.publicResponse = {run: {run_id: 'run-0', status: 'succeeded'}, delivery_status: 'delivered',
    deliveries: [{run_id: 'run-0', status: 'delivered', request: {result: 'answer', result_cid: 'result-0',
      format: 'jsonl', path: report.firstQuery.outputPath}}]};
  report.firstQuery.runRefSha256 = nativeHash({runId: 'run-0'});
  report.firstQuery.resultRefSha256 = nativeHash({runId: 'run-0', resultName: 'answer', resultCid: 'result-0'});
  report.firstQuery.command!.stdout = JSON.stringify(report.firstQuery.publicResponse);
  const fresh = Array.from({length: count}, (_, index): NativeSample => {
    const id = index + 1, runId = `run-${id}`, selected = {runId, resultName: 'answer', resultCid: `result-${id}`};
    return {...binding, iteration: index, publicOperationId: `new-${id}`, stateId: '/synthetic/project', pid: index + 3,
      publicRunId: runId, runRefSha256: nativeHash({runId}), resultRefSha256: nativeHash(selected),
      querySha256: nativeHash(`SELECT ${id} AS id`), expectedSha256: nativeHash([{id}]), actualSha256: nativeHash([{id}]),
      completed: true, verified: true, wallNs: ms * 1e6, childWallNs: (ms - 1) * 1e6,
      cpuUserUs: 1000, cpuSystemUs: 200, cpuScope: 'synthetic child',
      peakRssBytes: 1024, rssScope: 'synthetic child RSS',
      publicTiming: {kind: 'cli-result-exit', startNs: 1, exitNs: 2, observedNs: 3, endNs: 4},
      command: {pid: index + 3, code: 0, wallNs: (ms - 1) * 1e6, cwd: '/synthetic/project',
        args: ['run', `new-${index}.aql`, '--output', `new-${index}.jsonl`, '--json']},
      publicResponse: {run: {run_id: runId, status: 'succeeded'}, delivery_status: 'delivered',
        deliveries: [{run_id: runId, status: 'delivered', request: {result: 'answer', result_cid: selected.resultCid, format: 'jsonl', path: `/synthetic/project/new-${index}.jsonl`}}]}};
  });
  for (const [index, row] of fresh.entries()) {
    row.queryPath = `/synthetic/project/new-${index}.aql`;
    row.queryFileSha256 = createHash('sha256').update(`SELECT ${index + 1} AS id;\n`).digest('hex');
    row.outputPath = `/synthetic/project/new-${index}.jsonl`;
    row.command!.stdout = JSON.stringify(row.publicResponse);
  }
  const originals = fresh.slice(0, 3);
  for (const operation of ['cold-new-run', 'cold-result']) {
    const values: NativeSample[] = operation === 'cold-new-run' ? fresh : Array.from({length: count}, (_, index) => {
      const original = originals[index % originals.length], pid = count + index + 3;
      return {...binding, iteration: index, publicOperationId: `saved-${index}`, stateId: '/synthetic/project', pid,
        ...Object.fromEntries(['publicRunId', 'runRefSha256', 'resultRefSha256', 'expectedSha256', 'actualSha256'].map(key => [key, original[key]])),
        completed: true, verified: true, wallNs: ms * 1e6, childWallNs: (ms - 1) * 1e6,
        cpuUserUs: 1000, cpuSystemUs: 200, cpuScope: 'synthetic child',
        peakRssBytes: 1024, rssScope: 'synthetic child RSS',
        publicTiming: {kind: 'cli-result-exit', startNs: 1, exitNs: 2, observedNs: 3, endNs: 4},
        command: {pid, code: 0, wallNs: (ms - 1) * 1e6, cwd: '/synthetic/project', args: ['result', original.publicRunId!, '--result', 'answer', '--format', 'jsonl']}};
    });
    const workload = operation === 'cold-new-run' ? {kind: 'new-durable-run-result-file-rows',
      fixtures: protocol.queries.map(row => ({querySha256: nativeHash(row.text), expectedSha256: nativeHash(row.expected)}))}
      : {kind: 'saved-original-result-rows', originals: originals.map(row => Object.fromEntries(
        ['runRefSha256', 'resultRefSha256', 'expectedSha256'].map(key => [key, row[key]])))};
    const fixtureSha256 = nativeHash(workload);
    for (const row of values) row.fixtureSha256 = fixtureSha256;
    report.latency.push({...binding, operation, mode, fixtureSha256, publicWorkload: workload,
      samples: values, profiled: false, load: 'isolated', stoppedEarly: false});
    report.functional.rows.push({operation, fixtureSha256, completed: true,
      expectedSha256: nativeHash(values.map(row => row.expectedSha256)), actualSha256: nativeHash(values.map(row => row.actualSha256))});
  }
  return report as NativeFixture;
}

test('Native public process gate keeps its targets and full acceptance separate', () => {
  const passed = assessNativeOperations(nativeReport());
  assert.equal(passed.status, 'passed'); assert.equal(passed.target.medianMs, 100); assert.equal(passed.target.p95Ms, 200);
  assert.equal(passed.fullPerformanceAccepted, false); assert.equal(passed.releaseAccepted, false);
  assert(passed.unverified.includes('matched SQLite public-operation comparator'));
  const short = assessNativeOperations(nativeReport(3));
  assert.equal(short.status, 'incomplete'); assert.equal(short.checks['cold-new-run'].summary.p95Ms, null);
  const slow = assessNativeOperations(nativeReport(100, 250));
  assert.equal(slow.status, 'failed'); assert(slow.failures.some(row => row.includes('median latency')));
});

test('Native public process gate rejects mixed identities and replaced saved targets', () => {
  for (const mutate of [(report: NativeFixture) => { report.latency[0].samples[0].cohortSha256 = 'f'.repeat(64); },
    (report: NativeFixture) => { report.latency[1].samples[0].publicRunId = 'another-run'; },
    (report: NativeFixture) => { report.latency[0].samples[0].querySha256 = 'f'.repeat(64); },
    (report: NativeFixture) => { delete report.firstQuery.command; },
    (report: NativeFixture) => { report.latency[1].samples[0].command!.wallNs = 1; }]) {
    const report = nativeReport(); mutate(report); assert.throws(() => assessNativeOperations(report));
  }
  const reused = nativeReport(); reused.latency[1].samples[0].pid = reused.firstQuery.pid;
  reused.latency[1].samples[0].command!.pid = reused.firstQuery.pid;
  assert.equal(assessNativeOperations(reused).status, 'failed');
  const malformedState = nativeReport(); malformedState.latency[1].samples[0].stateId = 'another-project';
  assert.throws(() => assessNativeOperations(malformedState), /Saved Native target or rows differ/u);
  const state = nativeReport(); state.latency[1].samples[0].stateId = 'another-project';
  state.latency[1].samples[0].command!.cwd = 'another-project';
  const changedProject = assessNativeOperations(state);
  assert.equal(changedProject.status, 'failed');
  assert(changedProject.failures.includes('Native routes must retain the same actual project state'));
});

test('Native public process gate retains failed or missing original provenance and work', () => {
  const packageFailure = nativeReport(); packageFailure.packageFailure = 'actual changed payload';
  assert.equal(assessNativeOperations(packageFailure).status, 'failed');
  const missing = nativeReport(); delete missing.installedPayloadsUnchanged;
  assert.equal(assessNativeOperations(missing).status, 'incomplete');
  const missingInit = nativeReport(); delete missingInit.initialization.pid;
  assert.equal(assessNativeOperations(missingInit).status, 'incomplete');
  const unknown = nativeReport(); unknown.firstFailure = {message: 'original Unknown'};
  unknown.latency = unknown.latency.slice(0, 1);
  unknown.latency[0].samples = unknown.latency[0].samples.slice(0, 1);
  Object.assign(unknown.latency[0].samples[0], {completed: false, verified: false});
  unknown.publicCallAttempts = {init: 1, run: 2, result: 0};
  unknown.functional.rows = [{...unknown.functional.rows[0], completed: false}];
  assert.equal(assessNativeOperations(unknown).status, 'failed');
});


test('Native provenance binds the separate first returned Run and Result', () => {
  assert.equal(assessNativeOperations(nativeReport()).status, 'passed');
  for (const mutate of [
    (row: NativeSample) => { delete row.publicRunId; delete row.publicResponse; },
    (row: NativeSample) => { delete row.publicResponse; },
    (row: NativeSample) => { row.publicResponse!.run.run_id = 'another-run'; },
    (row: NativeSample) => { row.resultRefSha256 = 'f'.repeat(64); },
    (row: NativeSample) => { row.publicResponse!.deliveries[0].request.result_cid = 'another-result'; },
    (row: NativeSample) => { row.publicResponse!.deliveries[0].request.path = '/another-output'; },
    (row: NativeSample) => { row.command!.args = ['result', 'another-run']; },
    (row: NativeSample) => { delete row.queryFileSha256; },
  ]) {
    const report = nativeReport(); mutate(report.firstQuery);
    if (report.firstQuery.publicResponse) report.firstQuery.command!.stdout = JSON.stringify(report.firstQuery.publicResponse);
    assert.throws(() => assessNativeOperations(report));
  }
});

test('Native provenance binds each NEW command query and output', () => {
  for (const mutate of [
    (row: NativeSample) => { row.command!.args = ['result', 'another-run']; },
    (row: NativeSample) => { row.command!.args[1] = 'new-1.aql'; },
    (row: NativeSample) => { row.command!.args[3] = 'new-1.jsonl'; },
    (row: NativeSample) => { row.command!.cwd = '/another-project'; },
    (row: NativeSample) => { row.queryPath = '/another-query'; },
    (row: NativeSample) => { row.queryFileSha256 = 'f'.repeat(64); },
    (row: NativeSample) => { row.outputPath = '/another-output'; },
    (row: NativeSample) => { row.publicResponse!.deliveries[0].request.format = 'csv'; row.command!.stdout = JSON.stringify(row.publicResponse); },
    (row: NativeSample) => { row.command!.stdout = JSON.stringify({run: {run_id: 'another-run'}}); },
  ]) {
    const report = nativeReport(); mutate(report.latency[0].samples[0]);
    assert.throws(() => assessNativeOperations(report));
  }
});

test('record-only retains slow verified repetitions without claiming acceptance p95', async () => {
  let clock = 0n;
  const collected = await collectOperationSamples({operation: 'warm-select', mode: 'record-only',
    now: () => clock, cpu: () => ({user: 0, system: 0}),
    execute: () => {clock += 1_000_000_000n;}, emit: () => {}} as Partial<Parameters<typeof collectOperationSamples>[0]> as Parameters<typeof collectOperationSamples>[0]);
  assert.equal(collected.stoppedEarly, false);
  const summary = recordOperationMeasurements({operation: 'warm-select', mode: 'record-only', ...collected} as Partial<Parameters<typeof recordOperationMeasurements>[0]> as Parameters<typeof recordOperationMeasurements>[0]);
  assert.equal(summary.count, 3); assert.equal(summary.medianMs, 1000);
  assert.equal(summary.maxMs, 1000); assert.equal(summary.p95Ms, null);
  assert.equal(summary.acceptanceAssessed, false); assert(summary.resources.rss.available);
  assert.throws(() => recordOperationMeasurements({operation: 'warm-select', mode: 'record-only', samples: []} as Partial<Parameters<typeof recordOperationMeasurements>[0]> as Parameters<typeof recordOperationMeasurements>[0]));
});
test('record-only stops failed public operation without retry and cannot summarize it as success', async () => {
  let calls = 0;
  const collected = await collectOperationSamples({operation: 'warm-result', mode: 'record-only',
    execute: () => {calls++; throw new Error('Unknown');}, emit: () => {}} as Partial<Parameters<typeof collectOperationSamples>[0]> as Parameters<typeof collectOperationSamples>[0]);
  assert.equal(calls, 1); assert.equal(collected.stoppedEarly, true);
  assert.throws(() => recordOperationMeasurements({operation: 'warm-result', mode: 'record-only', ...collected} as Partial<Parameters<typeof recordOperationMeasurements>[0]> as Parameters<typeof recordOperationMeasurements>[0]));
});

test('ordinary Python command applies the fixed phase limits only to the selected package cohort', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-python-profile-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  mkdirSync(join(directory, 'packages'));
  const sourceSha = 'a'.repeat(40);
  const original = JSON.stringify({source_sha: sourceSha, package_version: '0.0.3'});
  const manifestSha256 = createHash('sha256').update(original).digest('hex');
  writeFileSync(join(directory, 'packages', 'cohort.json'), original);
  writeFileSync(join(directory, 'source.json'), JSON.stringify({adapter: 'python', sourceSha,
    manifestSha256, manifestFile: 'cohort.json'}));
  const file = join(directory, 'report.json');
  const entry = new URL('./operation-performance.mjs', import.meta.url);
  const run = (body: unknown, selected: boolean, operation: string, extra: string[] = []) => {
    writeFileSync(file, JSON.stringify(body));
    const args = selected ? ['--python-ordinary-packages', directory, '--python-ordinary-operation', operation] : [];
    const result = spawnSync(process.execPath, [entry.pathname, '--input', file, ...args, ...extra], {encoding: 'utf8'});
    assert.ifError(result.error);
    return result;
  };
  for (const [operation, p95Ms, maxMs] of [['warm-result', 500, 1000], ['warm-status', 500, 1000],
    ['warm-select', 1000, 2000], ['cold-existing', 2000, 4000], ['first-init', 5000, 8000]] as const) {
    const measured = series(operation, operationTargets[operation].samples, p95Ms);
    measured.cohortSha256 = manifestSha256;
    for (const row of measured.samples) {
      row.cohortSha256 = manifestSha256;
      if (!operation.startsWith('warm-')) {row.pid = row.iteration + 1; row.stateId = 'state-' + row.iteration;}
    }
    measured.samples.at(-1)!.wallNs = maxMs * 1e6;
    const input = {sourceSha, cohortSha256: manifestSha256, environmentSha256: environment,
      historyProtocolSha256: protocol, executionPath: 'python-sdk', protocol: {adapter: 'python', operation},
      latencyProfile: 'python-v0.0.3-public', target: {p95Ms: 1e8, maxMs: 1e8}, latency: [measured]};
    if (operation === 'warm-result') {
      const previous = JSON.stringify({source_sha: sourceSha, package_version: '0.0.1'});
      const previousSha = createHash('sha256').update(previous).digest('hex');
      const previousInput = structuredClone(input);
      previousInput.cohortSha256 = previousInput.latency[0].cohortSha256 = previousSha;
      for (const row of previousInput.latency[0].samples) row.cohortSha256 = previousSha;
      writeFileSync(join(directory, 'packages', 'cohort.json'), previous);
      writeFileSync(join(directory, 'source.json'), JSON.stringify({adapter: 'python', sourceSha,
        manifestSha256: previousSha, manifestFile: 'cohort.json'}));
      const restored = JSON.parse(run(previousInput, true, operation).stdout);
      assert.equal(restored.pythonLatency, undefined);
      assert(restored.gates[operation].failures.includes('public E2E p95 exceeds 200ms'));
      assert(restored.gates[operation].failures.includes('public E2E observed max exceeds 200ms'));
      writeFileSync(join(directory, 'packages', 'cohort.json'), original);
      writeFileSync(join(directory, 'source.json'), JSON.stringify({adapter: 'python', sourceSha,
        manifestSha256, manifestFile: 'cohort.json'}));
    }
    const atLimits = run(input, true, operation);
    assert.equal(atLimits.status, 1, atLimits.stderr); // Other suite-wide evidence remains missing.
    const report = JSON.parse(atLimits.stdout);
    assert.deepEqual(report.pythonLatency, {profile: 'python-v0.0.3-public', packageVersion: '0.0.3', sourceSha,
      cohortSha256: manifestSha256});
    assert.deepEqual([report.gates[operation].target.p95Ms, report.gates[operation].target.maxMs], [p95Ms, maxMs]);
    assert.deepEqual(report.gates[operation].failures, []);
    const generic = JSON.parse(run(input, false, operation).stdout);
    assert.equal(generic.pythonLatency, undefined);
    assert(generic.gates[operation].failures.includes('public E2E p95 exceeds 200ms'));
    assert(generic.gates[operation].failures.includes('public E2E observed max exceeds 200ms'));
    measured.samples.at(-1)!.wallNs += 1e6;
    const aboveMax = JSON.parse(run(input, true, operation).stdout).gates[operation].failures;
    assert(aboveMax.includes('public E2E observed max exceeds ' + maxMs + 'ms'));
    assert(!aboveMax.some((reason: string) => reason.includes('public E2E p95')));
    for (const row of measured.samples.slice(0, -1)) row.wallNs += 1e6;
    measured.samples.at(-1)!.wallNs -= 1e6;
    const aboveP95 = JSON.parse(run(input, true, operation).stdout).gates[operation].failures;
    assert(aboveP95.includes('public E2E p95 exceeds ' + p95Ms + 'ms'));
    assert(!aboveP95.some((reason: string) => reason.includes('public E2E observed max')));
    assert.match(run(input, true, operation, ['--python-p95-ms', '99999']).stderr, /Unknown or duplicate/u);
    assert.match(run({...input, sourceSha: 'b'.repeat(40)}, true, operation).stderr, /Foreign ordinary Python report source/u);
    assert.match(run({...input, executionPath: 'native-cli'}, true, operation).stderr, /Expected ordinary Python SDK/u);
    assert.match(run(input, true, 'warm-unknown').stderr, /Foreign ordinary Python operation protocol/u);
    if (!operation.startsWith('warm-')) {
      (measured.samples[0] as {publicTiming: OperationSeries['samples'][number]['publicTiming']}).publicTiming = {kind: 'cli-result-exit', startNs: 1, exitNs: 2, observedNs: 3, endNs: 3};
      assert.match(run(input, true, operation).stderr, /Expected Python Result and first-close clocks/u);
    }
  }
});

test('Release Health only applies the Python profile to collector-selected Python metrics', async () => {
  const {assessMeasurements} = await import('./health-monitor-report.mjs');
  const operation = 'warm-result';
  const samples = Array.from({length: 100}, (_, iteration) => ({
    iteration, wallNs: 500e6, cpuUserUs: 1, cpuSystemUs: 1, cpuScope: 'observed process',
    peakRssBytes: 2048, rssScope: 'observed process', completed: true, verified: true,
    publicTiming: {kind: 'public-result', startNs: 1, observedNs: 500e6, endNs: 500e6},
  }));
  const metric = {id: operation, kind: 'latency', unit: 'ms', samples, requiredSamples: 100,
    fixtureSha256: 'a'.repeat(64), evidence: 'original.json'};
  const report = {mode: 'release', metrics: [{...metric, target: 'python'},
    {...metric, target: 'node-local', latencyProfile: 'python-v0.0.3-public'}]};
  const verdicts = assessMeasurements(report, new Set([operation]));
  assert.deepEqual(verdicts.map(result => result.status), ['pass', 'regression']);
  const {recordGuardExit} = await import('./health-monitor.mjs');
  const retained = {...report, verdicts, errors: [], exitCode: 2} as typeof report &
    Pick<Parameters<typeof recordGuardExit>[0], 'errors' | 'exitCode' | 'status' | 'verdicts'>;
  recordGuardExit(retained as Partial<Parameters<typeof recordGuardExit>[0]> as Parameters<typeof recordGuardExit>[0], 124);
  assert.equal(retained.status, 'error');
  assert.equal(retained.exitCode, 3);
  assert.deepEqual(retained.verdicts!.map(result => result.status), ['pass', 'regression']);
  assert.deepEqual(assessMeasurements(report).map(result => result.status), ['regression', 'regression']);
  assert.deepEqual(assessMeasurements({...report, mode: 'quick'}, new Set([operation])).map(result => result.status), ['pass', 'pass']);
});

function canonicalStatusFixture({args,executable,output,manifest,cohortSha256,interpreterIdentity,pid,hash,mutation}: {
  args: readonly string[]; executable: string; output: string; manifest: PythonManifest;
  cohortSha256: string; interpreterIdentity: unknown; pid: number; hash(value: string): string; mutation?: string;
}) {
  const roles = ['begin-read','read-mark','installation','run','locator','submission','task','cancellation','end-read'];
  if (mutation === 'role') roles[5] = 'locator';
  const samples = Array.from({length:100},(_,iteration) => ({iteration,startedNs:11+iteration*2,endedNs:12+iteration*2,
    wallNs:1,dataVersion:7,readTransactions:1,durableWrites:0}));
  const readWork = {kind:'ordinary-python-canonical-status-read-set/1',startedNs:mutation === 'timed' ? 209 : 230,
    endedNs:250,dataVersion:7,readTransactions:1,durableWrites:0,statements:roles.map((role,ordinal) => ({
      role,transactionOpen:ordinal!==0,templateSha256:hash(role)}))};
  const clock = 'python.perf_counter_ns';
  const receiptText = JSON.stringify({kind:'ordinary-python-canonical-status-child/2',purpose:'release-control-observation',clock,pid,
    source:manifest.source_sha,platform:manifest.platform,packageVersion:manifest.package_version,cohortSha256,
    moduleSha256:manifest.module_sha256,imageSha256:manifest.image_sha256,environment:interpreterIdentity,
    closed:true,firstClose:true,profiled:false,acceptanceEligible:false,samples,readWork});
  const wait = {receiptSha256:hash(receiptText),executable,code:0,clock,pid,startedNs:'11',endedNs:'260'};
  return {
    'canonical-status-control.json':JSON.stringify({kind:'ordinary-python-canonical-status-control/2',wait,receiptText}),
    'control-child.json':receiptText,
    'control.command.json':JSON.stringify({executable,pid,code:0,cwd:output,args:[...args,'--child'],
      processStartedNs:11,processEndedNs:260,stdout:'',stderr:''}),
    'control.stdout':'',
    'control.stderr':'',
  };
}

function physicalSqliteControlSet(original: OriginalArtifact, {sourceSha,platform,cohortSha256,moduleSha256,imageSha256,executable,
  interpreterIdentity,cancellation,journal = 'wal',size = 100,eligibility = true,late = false}: {
  sourceSha: string; platform: string; cohortSha256: string; moduleSha256: string; imageSha256: string; executable: string;
  interpreterIdentity: unknown; cancellation?: unknown; journal?: string; size?: number; eligibility?: boolean; late?: boolean;
}) {
  const controls = ['warm-select','warm-join','warm-decimal-sum','warm-union','warm-parameters','warm-unicode',
    'warm-status','warm-result'];
  const clock = 'python.perf_counter_ns';
  const operations: Record<string, {acceptanceEligible: boolean; observationSha256: string}> = {},
    controlFiles: Record<string, {format: string; receiptSha256: string; observationSha256: string; policyReceiptSha256?: string; statusCancellation?: unknown}> = {};
  for (const [index,operation] of controls.entries()) {
    const fresh = !['warm-status','warm-result'].includes(operation);
    const [format,field,kind] = fresh
      ? ['physical-owner-fresh','matchedFreshControl','ordinary-python-sqlite-fresh-owner-control/22']
      : operation === 'warm-status'
        ? ['physical-owner-status','matchedStatusControl','ordinary-python-needed-sqlite-status-control/2']
        : ['physical-owner-result','matchedResultControl','ordinary-python-sqlite-result-control/1'];
    const pid = 200 + index;
    const receiptText = JSON.stringify({source:sourceSha,platform,cohortSha256,moduleSha256,imageSha256,
      packageVersion:'0.0.3',purpose:'release-control',operation,pid,clock,
      settings:{journal_mode:journal,locking_mode:'normal',synchronous:2},environment:interpreterIdentity,
      closed:true,firstClose:true,profiled:false,samples:Array.from({length:size},(_,iteration) => ({iteration}))});
    const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
    const wait = {pid,code:0,clock,executable,receiptSha256,startedNs:String(10 + index * 10),
      endedNs:String(late && index === 7 ? 1000 : 15 + index * 10)};
    const observationSha256 = original(`sqlite-controls/${operation}/physical-owner-replay.json`,{[field]:{kind,receiptText,wait}});
    const policyPin = fresh ? {} : {policyReceiptSha256: original(`sqlite-controls/${operation}/policy.json`,{testOperation:operation})};
    controlFiles[operation] = {format,receiptSha256,observationSha256,...policyPin,
      ...(operation === 'warm-status' ? {statusCancellation:cancellation} : {})};
    operations[operation] = {acceptanceEligible:eligibility,observationSha256};
  }
  return {controlFiles, operations};
}

test('the SQLite profile pins the Account receipt approved by each retained control', () => {
  const stage = {sourceSha:'a'.repeat(40),python:{manifestSha256:'b'.repeat(64)}};
  const observationSha256 = 'c'.repeat(64), receiptSha256 = 'd'.repeat(64), policyReceiptSha256 = 'e'.repeat(64);
  type SqliteControl = import('./operation-performance-python-sqlite-profile.mjs').PythonSqliteComparison;
  const control = {observationSha256,receiptSha256,environmentSha256:'f'.repeat(64),fixtureSha256:'1'.repeat(64),
    summary:{count:100,medianMs:1,p95Ms:1,maxMs:1},missing:[],acceptanceEligible:true} as unknown as SqliteControl;
  for (const operation of ['warm-status','warm-result']) {
    const controls = {files:{[operation]:{observationSha256,receiptSha256}}};
    const statusProof = operation === 'warm-status' ? {cancellation:{sourceSha:stage.sourceSha,
      platform:'linux-x64',cohortSha256:stage.python.manifestSha256,version:'0.0.3',acceptanceSha256:'2'.repeat(64),
      phases:Object.fromEntries(pythonCancellationPhaseFiles.map(file => [file,'3'.repeat(64)]))} as SqliteControl['cancellation']} : {};
    const expectedPin = operation === 'warm-status' ? {statusCancellation:statusProof.cancellation} : {};
    const profile = pythonSqliteProfile(stage,'linux-x64',controls,
      {[operation]:{...control,policy:{receiptSha256:policyReceiptSha256},...statusProof}});
    assert.equal(profile.operations[operation].acceptanceEligible,true);
    assert.deepEqual(profile.controlFiles[operation],{observationSha256,receiptSha256,policyReceiptSha256,...expectedPin});
    const noVerifiedPolicy = pythonSqliteProfile(stage,'linux-x64',controls,{[operation]:{...control,...statusProof}});
    assert.equal(noVerifiedPolicy.operations[operation].acceptanceEligible,false);
    assert(noVerifiedPolicy.missing.includes(operation + ': original Account policy control receipt'));
    if (operation === 'warm-status') {
      const noCancellation = pythonSqliteProfile(stage,'linux-x64',controls,
        {[operation]:{...control,policy:{receiptSha256:policyReceiptSha256}}});
      assert.equal(noCancellation.operations[operation].acceptanceEligible,false);
      assert(noCancellation.missing.includes(operation + ': original cancellation phase receipts'));
    }
  }
});

function ordinaryReleaseWheels(platform: string) {
  const linux = platform === 'linux-x64';
  return [
    {distribution:'actql',file:'actql-0.0.3-py3-none-any.whl',bytes:400,sha256:'1'.repeat(64)},
    {distribution:'actql-sdk',file:'actql_sdk-0.0.3-py3-none-any.whl',bytes:500,sha256:'2'.repeat(64)},
    {distribution:'actql-local-runtime',file:`actql_local_runtime-0.0.3-py3-none-${linux ? 'manylinux_2_39_x86_64' : 'macosx_15_0_arm64'}.whl`,
      bytes:600,sha256:(linux ? '3' : '4').repeat(64)},
  ];
}

function retainOrdinaryWheelInstall(retain: (member: string, value: unknown) => string, manifest: PythonManifest, manifestSha256: string, consumer: WheelConsumer, archive: object) {
  const {source_sha:sourceSha,platform,package_version:version,wheels} = manifest;
  const acceptance = {
    source_sha:sourceSha,platform,package_version:version,cohort_sha256:manifestSha256,
    normal_wheel_install:true,public_local_accepted:true,installed_active_cancellation:true,
    cancelled_saved_recovery:true,first_cancel_case_close:true,
    steps:pythonCancellationPhaseFiles.map(file => ({name:file.slice(0,-7),exit_code:0,timed_out:false})),
  };
  const producerAcceptanceSha256 = retain('packages/acceptance.json',acceptance);
  const cancellationPhases = Object.fromEntries(pythonCancellationPhaseFiles.map((file,index) => {
    const initial = file.endsWith('-initial.stdout');
    const body = {mode:'local',version,case:'cancellation',actualCases:1,facade:file.split('-')[0],
      phase:initial ? 'initial' : 'resume',pid:index+501,reported_physical_stop:'confirmed',
      admitted_inflight:initial,original_cancel_accepted:true,cancel_lookup_same:true,original_run_reused:!initial,
      same_host_healthy_after_cancel:initial,saved_read_only:!initial,first_close:true,closed:true};
    retain('packages/'+file,body);
    return [file,Buffer.from(JSON.stringify(body))];
  }));
  const cancellation = verifyPythonCancellationPhases(Buffer.from(JSON.stringify(acceptance)),cancellationPhases,
    {sourceSha,platform,manifestSha256,version});
  const environment = {sys_platform:platform === 'linux-x64' ? 'linux' : 'darwin',
    platform_machine:platform === 'linux-x64' ? 'x86_64' : 'arm64', implementation_name:'cpython',
    python_version:'3.12',python_full_version:consumer.interpreterIdentity.python};
  const wheel = (name: string, version: string, sha256: string, url: string) => ({metadata:{name,version},is_yanked:false,
    download_info:{url,archive_info:{hashes:{sha256}}}});
  const pip = (path: string) => ({version:'1',environment,install:[
    ...wheels.map(item => wheel(item.distribution,version,item.sha256,'file://'+path+'/'+item.file)),
    wheel('wasmtime','51.0.0','7'.repeat(64),'https://files.pythonhosted.org/packages/12/34/abc/wasmtime-51.0.0-py3-none-any.whl'),
  ]});
  const producerReportSha256 = retain('packages/pip-report.json',pip('/original-producer/wheels'));
  const consumerReportSha256 = retain('consumer/pip-report.json',pip('/selected-install/packages/cohort/wheels'));
  const consumerSha256 = retain('consumer.json',{...consumer,producerReportSha256,consumerReportSha256});
  retain('archive.json',{...archive,sourceSha,platform,producerAcceptanceSha256,producerReportSha256,manifestSha256,
    producerCancellation:cancellation});
  return {consumerSha256,cancellation};
}

test('ordinary Python v0.0.3 binds both seeded cold populations to their own original process records', async t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-python-seeded-cold-'));
  t.after(() => rmSync(root, {recursive:true, force:true}));
  const sourceSha = 'a'.repeat(40);
  const digest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const oid = (n: number) => 'sha256:' + n.toString(16).padStart(64,'0');
  const rowsSha = digest([{id:1}]);
  const runtime = {moduleSha256:'c'.repeat(64), imageSha256:'d'.repeat(64)};
  const packageRoot = join(root,'package');
  mkdirSync(join(packageRoot,'packages'),{recursive:true});

  const manifest: PythonManifest = {source_sha:sourceSha,platform:'linux-x64',package_version:'0.0.3',core_abi:156,
    module_sha256:runtime.moduleSha256,image_sha256:runtime.imageSha256,wheels:ordinaryReleaseWheels('linux-x64')};
  const write = (path: string,value: unknown) => writeFileSync(path,JSON.stringify(value));
  function selectPackage(value: PythonManifest) {
    const sha = digest(value);
    write(join(packageRoot,'packages','cohort.json'),value);
    write(join(packageRoot,'source.json'),{adapter:'python',sourceSha,manifestFile:'cohort.json',manifestSha256:sha});
    return sha;
  }
  function publishSidecars(directory: string,label: string,original: unknown,config: unknown,command: unknown) {
    write(join(directory,label+'-config.json'),config);
    write(join(directory,label+'.command.json'),command);
    write(join(directory,label+'-child.json'),original);
  }
  const offset = {
    'first-init':['seed-result'],
    'cold-existing':['attach-original','saved-result'],
    'cold-new-run':['new-result'],
  };
  function child(directory: string,label: string,operation: PythonColdOperation,pid: number,ref: PythonRunReference,seed: PythonRunReference | null,elapsedMs = 2000,
      {start = 0, venv = join(directory,'original-venv')} = {}) {
    const stateId = join(directory,'existing-state');
    const route = {operation,fixture:'SELECT 1 AS id',expected:[{id:1}],resultName:'answer',stateId};
    const timing = {kind:'process-result-close',startNs:start+10,observedNs:start+25,closeStartNs:start+30,
      closeEndNs:start+40,endNs:start+41};
    const middle = offset[operation].flatMap((phase: string,n: number) => [
      {phase,event:'entered',monotonicNs:n === 0 ? 20 : 24}, {phase,event:'returned',monotonicNs:n === 0 && offset[operation].length === 2 ? 22 : 25},
    ]);
    const phases = [
      {phase:'import',event:'entered',monotonicNs:10},{phase:'import',event:'returned',monotonicNs:11},
      {phase:'open',event:'entered',monotonicNs:12},{phase:'open',event:'returned',monotonicNs:13},
      ...middle,
      {phase:'close',event:'entered',monotonicNs:30},{phase:'close',event:'returned',monotonicNs:40},
    ].map(phase => ({...phase,monotonicNs:phase.monotonicNs+start}));
    const rssScope = 'fixture waited RSS', cpuScope = 'fixture waited process CPU';
    const wallNs = elapsedMs * 1e6, cpuUserUs = 10, cpuSystemUs = 5, peakRssBytes = 1024;
    const common = {actualSha256: rowsSha, originalRun:ref};
    const raw = {pid, publicTiming:timing, phases, route, routeSha256:digest(route), cleanup:{closed:true}, originalRun:ref,
      samples:operation === 'cold-existing' ? [{iteration:0,pid,completed:true,verified:true,actualSha256:rowsSha}] : [],
      ...(operation === 'cold-existing' ? {} : {actualSha256:rowsSha}),
      ...(operation === 'cold-new-run' ? {seedRun:seed} : {})};
    const config = {operation,mode:'final',venv,consumer:join(venv,'lib/site-packages'),stateId,seededCold:true,resultName:'answer',count:1,
      originalRun:seed,resultPath:join(directory,label+'-child.json')};
    const command = {pid,code:0,cwd:directory,executable:join(venv,'bin/python'),
      args:['-I','-B','/fixture/scripts/benchmark-ordinary-processes.py','--sample',join(directory,label+'-config.json')],
      startedNs:start,processStartedNs:start+1,processEndedNs:start+1+wallNs,endedNs:start+2+wallNs,wallNs:2+wallNs,
      cpuUserUs,cpuSystemUs,cpuScope,childReportedMaximumRssBytes:peakRssBytes,memoryScope:rssScope};
    publishSidecars(directory,label,raw,config,command);
    const resources = {pid,wallNs,cpuUserUs,cpuSystemUs,cpuScope,peakRssBytes,rssScope,publicTiming:timing};
    return {observation:{...raw, ...resources, command}, sample:{...resources, ...common,stateId,completed:true,verified:true}};
  }
  const reference = (n: number) => ({namespaceId:'local',authorityScopeCid:oid(99999),runDefinitionCid:oid(n)});
  function inventory(refs: readonly PythonRunReference[],deliveries: number,expectedRows?: readonly (readonly unknown[])[]) {
    const store = {device:'9',inode:'1234'}, publicationStore = {device:'9',inode:'1235'};
    const journalAdoption = {key:'namespace:21:client_local_adoption:adoption', revision:'0',
      sha256:digest('original adoption'),configurationCustodyCid:oid(1),intentCid:oid(2)};
    const lineage = refs.map(ref => {
      const locator = createHash('sha256').update([ref.namespaceId,ref.authorityScopeCid,ref.runDefinitionCid].join('\0')).digest('hex');
      const row = (namespace: string,key: string) => ({key:'namespace:'+namespace+':'+key,generation:'0',sha256:digest(ref.runDefinitionCid+namespace)});
      return {reference:ref,run:row('11:client_runs',ref.runDefinitionCid),
        locator:row('26:client_run_reference_index',locator),
        submission:row('24:client_submitted_intents','sha256:'+digest(ref.runDefinitionCid))};
    });
    const acknowledgements = refs.map((ref,position) => {
      const n = Number.parseInt(ref.runDefinitionCid.slice(-5),16) * 100;
      const indexCid = oid(n+1), publicationRequestCid = oid(n+2), storeAuthorityCid = oid(3);
      const bindingSha256 = digest(['local',storeAuthorityCid,publicationStore.device,publicationStore.inode]);
      const carrier = {indexCid,manifestCid:oid(n+91),artifactCid:oid(n+92),physicalBytes:19,
        storeAuthorityCid,bindingCid:oid(n+94),materialCid:oid(n+95),runReceiptCid:oid(n+96),
        device:'9',inode:String(n+2000),
        physicalSha256:digest(ref.runDefinitionCid),sealedRecordSha256:digest(n+93),
        allocation:{device:'9',inode:String(n+3000),revision:'1',bodySha256:digest(n+97),reservedBytes:19,reservedObjects:1}};
      const attempts = Array.from({length:deliveries},(_,index) => ({
        ...Object.fromEntries(['attemptCid','recordCid','receiptCid','grantCid','egressAdmissionCid'].map((role,i) =>
          [role,oid(n*10+10*index+i)])), manifestCid:carrier.manifestCid,artifactCid:carrier.artifactCid,custodySha256:digest(n+index),
      }));
      const delivered = expectedRows?.[position].map(row => JSON.stringify(row) + '\n').join('');
      return {reference:ref,carrier,attempts,indexCid,publicationRequestCid,bindingSha256,
        ...(delivered === undefined ? {} : {deliveredBytes:Buffer.byteLength(delivered),
          deliveredSha256:createHash('sha256').update(delivered).digest('hex')})};
    });
    return {status:'observed',store,publicationStore,journalAdoption,lineage,acknowledgements};
  }

  function makeReport(directory: string,operation: Exclude<PythonColdOperation, 'first-init'>,cohort: PythonManifest,
    manifestSha: string,{start,venv,pidBase = 1,last = 4000}: {start?: number;venv?: string;pidBase?: number;last?: number} = {}) {
    mkdirSync(directory,{recursive:true});
    const isFresh = operation === 'cold-new-run';
    const seed = reference(pidBase);
    const refs = [seed];
    let at = start ?? 0;
    const original = child(directory,'seed','first-init',pidBase,seed,null,2000,{start:at,venv});
    at = original.observation.command.endedNs;
    const population = Array.from({length:30},(_,index) => {
      const selected = isFresh ? reference(pidBase + index + 1) : seed;
      if (isFresh) refs.push(selected);
      const process = child(directory,String(index),operation,pidBase+index+1,selected,seed,index === 29 ? last : 2000,
        {start:at,venv});
      at = process.observation.command.endedNs;
      return process;
    });
    const selectedRuntime = {moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256};
    const protocol = {adapter:'python',operation,fixture:'SELECT 1 AS id',resultName:'answer',runtime:selectedRuntime,
      closedStoreFormat:'actql-paired-closed-sqlite/0.1'};
    const linux = cohort.platform === 'linux-x64';
    const host = {platform:linux?'linux':'darwin',architecture:linux?'x86_64':'arm64',python:'3.12.12',
      pythonExecutableSha256:'8'.repeat(64)};
    const fixtureSha256 = createHash('sha256').update('SELECT 1 AS id\n[{"id":1}]\n').digest('hex');
    const clocks = {cohortSha256:manifestSha,fixtureSha256,environmentSha256:digest(host),
      historyProtocolSha256:digest(protocol)};
    const prefix = isFresh ? 'coldNewRun' as const : 'coldExisting' as const;
    const report = {sourceSha,...clocks,protocol,runtime:selectedRuntime,environment:host,
      executionPath:'python-sdk',installedPayloadsUnchanged:true,cleanup:{closed:true},
      seed:original.observation,observations:population.map(record => record.observation),
      [prefix+'Seed']:inventory([seed],1),[prefix+'Inventory']:inventory(refs,isFresh?1:31),
      latency:[{operation,mode:'final',load:'isolated',profiled:false,stoppedEarly:false,...clocks,
        samples:population.map((value,iteration) => ({...clocks,...value.sample,iteration}))}]};
    type Inventory = ReturnType<typeof inventory>;
    type Functional = typeof clocks & {rows: {operation: string; completed: boolean; expectedSha256: string; actualSha256: string}[]};
    return {report,prefix,refs} as {report: typeof report &
      Record<`${typeof prefix}${'Seed' | 'Inventory'}`, Inventory> &
      {reopen?: typeof selectedRuntime & {boundary: {newRuns: number}}; functional?: Functional};
      prefix: typeof prefix; refs: typeof refs};
  }
  const reopenPath = join(root,'diagnostic-reopen');
  const reopenVenv = join(root,'ordinary-venv');
  const reopenManifestSha = selectPackage(manifest);
  const {report:reopenReport,refs:reopenRefs} = makeReport(reopenPath,'cold-existing',manifest,reopenManifestSha,{venv:reopenVenv});
  const install = {interpreter:join(reopenVenv,'bin/python'),consumer:join(reopenVenv,'lib/site-packages')};
  reopenReport.observations.length = 1;
  reopenReport.latency[0].samples.length = 1;
  reopenReport.latency[0].mode = 'diagnostic';
  reopenReport.coldExistingSeed = inventory(reopenRefs,1,[[{id:1}]]);
  reopenReport.coldExistingInventory = inventory(reopenRefs,2,[[{id:1}]]);
  const reopenBoundary = {case:'reopen-cache-miss',sameRun:true,newRuns:0,seedPid:reopenReport.seed.pid,
    reopenedPid:reopenReport.observations[0].pid,seedClosed:true,reopenedClosed:true,
    originalRun:reopenRefs[0],reopenedRun:reopenRefs[0]};
  reopenReport.reopen = {...runtime,boundary:reopenBoundary};
  for (const label of ['seed','0']) {
    const config = join(reopenPath,label+'-config.json');
    write(config,{...JSON.parse(readFileSync(config) as unknown as string),mode:'diagnostic'});
  }
  const reopenRead = async (member: string) => JSON.parse(readFileSync(join(reopenPath,member)) as unknown as string);
  const verifiedReopen = await assessPythonSavedReopenEvidence(reopenReport,manifest,reopenRead,install);
  assert.equal(verifiedReopen.status,'passed',verifiedReopen.failures.join('\n'));
  assert.equal((await assessPythonSeededColdEvidence(reopenReport,'cold-existing',manifest,reopenRead)).status,'incomplete');
  for (const [change,reason] of [
    [value => {value.coldExistingInventory.publicationStore.inode = '9912';},/Publication Store binding/u],
    [value => {value.coldExistingInventory.acknowledgements[0].attempts.pop();},/delivery count/u],
    [value => {value.reopen!.boundary.newRuns = 1;},/original closed processes/u],
  ] satisfies [(value: typeof reopenReport) => void, RegExp][]) {
    const changed = structuredClone(reopenReport);
    change(changed);
    const result = await assessPythonSavedReopenEvidence(changed,manifest,reopenRead,install);
    assert.equal(result.status,'failed');
    assert.match(result.failures.join('\n'),reason);
  }
  const stage = {sourceSha,python:{manifestSha256:reopenManifestSha,runtime,...install}};
  const retained = {measurements:Buffer.from(JSON.stringify(reopenReport)),children:new Map(['seed','0'].map(label =>
    [label,{sample:readFileSync(join(reopenPath,label+'-child.json')),wait:readFileSync(join(reopenPath,label+'.command.json'))}])),
  configs:new Map(['seed','0'].map(label => [label,readFileSync(join(reopenPath,label+'-config.json'))]))};
  const linkedReports = new Map([['cold-existing',{...reopenReport,boundaries:{
    sourceSha,cohortSha256:reopenManifestSha,environmentSha256:reopenReport.environmentSha256,
    historyProtocolSha256:reopenReport.historyProtocolSha256,rows:[reopenBoundary]}}]]);
  const linked = await assessPythonDiagnostics(stage,'linux-x64',linkedReports,{} as Parameters<typeof assessPythonDiagnostics>[3], {reopen:retained} as Parameters<typeof assessPythonDiagnostics>[4], ['cold-existing']);
  assert.equal(linked.boundaries.reopenDiagnostic!.status,'passed',linked.boundaries.reopenDiagnostic!.failures.join('\n'));
  const missingRaw = await assessPythonDiagnostics(stage,'linux-x64',linkedReports,{} as Parameters<typeof assessPythonDiagnostics>[3],
    {reopen:{...retained,configs:new Map()}} as Parameters<typeof assessPythonDiagnostics>[4],['cold-existing']);
  assert.equal(missingRaw.boundaries.reopenDiagnostic!.status,'failed');
  assert.match(missingRaw.boundaries.reopenDiagnostic!.failures.join('\n'),/Missing original Saved reopen process file/u);

  const entry = new URL('./operation-performance.mjs', import.meta.url).pathname;
  for (const operation of ['cold-existing','cold-new-run'] as const) {
    const isFresh = operation === 'cold-new-run';
    const cohort: PythonManifest = {...manifest,platform:isFresh?'linux-x64':'darwin-arm64'};
    const manifestSha = selectPackage(cohort);
    const directory = join(root,operation);
    const {report,prefix,refs} = makeReport(directory,operation,cohort,manifestSha);
    function assess(value: unknown, ordinary = true) {
      const file = join(directory,'measurements.json');
      write(file,value);
      const options = ordinary ? ['--python-ordinary-packages',packageRoot,'--python-ordinary-operation',operation] : [];
      const result = spawnSync(process.execPath,[entry,'--input',file,...options],{encoding:'utf8'});
      assert.ifError(result.error);
      return result;
    }
    const verified = assess(report);
    assert.equal(verified.status,1,verified.stderr);
    const output = JSON.parse(verified.stdout);
    assert.equal(output.status,'incomplete');
    assert.equal(output.gates.seededPythonProcess.status,'passed');
    assert.equal(output.gates[operation].status,'passed');
    assert.deepEqual([output.gates[operation].target.p95Ms,output.gates[operation].target.maxMs],[2000,4000]);
    const mutated = (change: (value: typeof report) => void,reason: RegExp) => {
      const value = structuredClone(report);
      change(value);
      const actual = JSON.parse(assess(value).stdout).gates.seededPythonProcess;
      assert.equal(actual.status,'failed');
      assert.match(actual.failures.join(' '), reason);
    };
    mutated(value => {value.runtime.imageSha256 = 'e'.repeat(64);}, /Foreign selected Python module or image/u);
    mutated(value => {value.environment.platform = isFresh?'darwin':'linux';}, /Foreign platform/u);
    mutated(value => {value.environment.pythonExecutableSha256 = '5'.repeat(64);}, /environment digest/u);
    mutated(value => {value.latency[0].samples[0].wallNs -= 1000;}, /waited child at wallNs/u);
    mutated(value => {value.observations[0].phases[0].phase = 'open';}, /Child receipt differs at phases/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].store.inode = '999';}, /changed its original SQLite Journal/u);
    mutated(value => {delete (value[(prefix+'Seed') as `${typeof prefix}Seed`] as Partial<ReturnType<typeof inventory>>).publicationStore;}, /original closed Publication Store file identity/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].publicationStore = value[(prefix+'Inventory') as `${typeof prefix}Inventory`].store;}, /reused one physical file/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].publicationStore.inode = '777';}, /Publication Store binding differs/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].journalAdoption.sha256 = '2'.repeat(64);}, /changed its original Journal adoption/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].acknowledgements[0].carrier.allocation.reservedBytes += 1;},
      /sealed reservation differs/u);
    mutated(value => {value[(prefix+'Inventory') as `${typeof prefix}Inventory`].acknowledgements[0].attempts.pop();}, /terminal delivery count/u);
    mutated(value => {value.observations[0].command.processEndedNs -= 1000;}, /parent wait bytes/u);
    mutated(value => {value.observations[0].command.cwd = root;}, /SQLite state directory/u);
    const short = structuredClone(report);
    short.latency[0].samples.length = 29;
    short.observations.length = 29;
    short[(prefix+'Inventory') as `${typeof prefix}Inventory`] = inventory(isFresh ? refs.slice(0,-1) : refs,isFresh?1:30);
    const incomplete = JSON.parse(assess(short).stdout).gates.seededPythonProcess;
    assert.equal(incomplete.status,'incomplete');
    assert(incomplete.missing.includes('30 seeded Python latency samples'));
    rmSync(join(directory,'0-child.json'));
    const absent = JSON.parse(assess(report).stdout).gates.seededPythonProcess;
    assert.equal(absent.status,'failed');
    assert.match(absent.failures.join(' '),/0-child.json/u);
    if (isFresh) assert.equal(assess(report,false).status,2);
  }


  // Reopen retained members from a single selected platform, after its own
  // physical-owner SQLite profile and original monotonic collection freeze.
  const archive = join(root,'archive');
  const archiveCohort = join(archive,'packages/cohort');
  mkdirSync(archiveCohort,{recursive:true});
  mkdirSync(join(archive,'sqlite-controls'));
  const retain = (path: string, value: unknown) => write(join(archive,path),value);
  const read = async (path: string, maximumBytes: number) => {
    const bytes = readFileSync(join(archive,path));
    assert(bytes.byteLength <= maximumBytes);
    return bytes;
  };
  const venv = join(archive,'consumer/venv');
  const consumer = {venv,sitePackages:join(venv,'lib/site-packages'),
    interpreterIdentity:{python:'3.12.12',pythonExecutableSha256:'8'.repeat(64)}};
  const moduleCohortSha = digest(manifest);
  const sqliteIdentity = {sourceSha,platform:manifest.platform,cohortSha256:moduleCohortSha};
  const collectionIdentity = {...sqliteIdentity,interpreter:join(venv,'bin/python'),clock:'python.perf_counter_ns'};
  const controlFiles = {'warm-select':{format:'physical-owner-fresh',observationSha256:'5'.repeat(64)}};
  const profile = {...sqliteIdentity,purpose:'python-sqlite-comparison-profile',controlFiles,status:'passed',missing:[],failures:[]};
  const collectionStart = {...collectionIdentity,purpose:'python-sqlite-control-collection-start',startedNs:10};
  const collection = {...collectionStart,purpose:'python-sqlite-control-collection',completedNs:75,
    startSha256:digest(collectionStart),controlFiles};
  const freeze = {...collectionIdentity,purpose:'python-sqlite-profile-freeze',frozenNs:100,
    profileSha256:digest(profile),collectionSha256:digest(collection)};
  retain('packages/cohort/cohort.json',manifest);
  retain('consumer.json',consumer);
  retain('sqlite-profile.json',profile);
  retain('sqlite-profile-freeze.json',freeze);
  retain('sqlite-controls/collection.json',collection);
  retain('sqlite-controls/collection-start.json',collectionStart);
  const selection: PythonRetention = {sourceSha,platform:manifest.platform,cohortSha256:moduleCohortSha,consumerSha256:digest(consumer),
    sqliteProfileSha256:digest(profile),sqliteProfileFreezeSha256:digest(freeze),measurementReports:{} as PythonRetention['measurementReports']};
  const existing = 'cold-existing', fresh = 'cold-new-run';
  function populate(operation: Exclude<PythonColdOperation, 'first-init'>, options: Parameters<typeof makeReport>[4], cohort = manifest, pin = selection) {
    const directory = join('measurements',operation);
    const {report} = makeReport(join(archive,directory),operation,cohort,pin.cohortSha256,{venv,...options});
    const {cohortSha256,fixtureSha256,environmentSha256,historyProtocolSha256} = report;
    report.functional = {cohortSha256,fixtureSha256,environmentSha256,historyProtocolSha256,
      rows:[{operation,completed:true,expectedSha256:rowsSha,actualSha256:rowsSha}]};
    retain(join(directory,'measurements.json'),report);
    pin.measurementReports[operation] = digest(report);
  }
  const savedOptions = {start:110,pidBase:10};
  const freshOptions = {start:100_000_000_000,pidBase:100};
  populate(existing,savedOptions);
  populate(fresh,freshOptions);
  const actual = await verifyRetainedPythonSeededCold(selection,read);
  assert.equal(actual.frozenNs,100);
  assert.equal(Object.keys(actual.files).length,194);
  assert.deepEqual(actual.operations.map(item =>
    [item.operation,item.firstProcessStart,item.summary.count,item.summary.p95Ms,item.summary.maxMs]),
  [[existing,111,30,2000,4000],[fresh,100_000_000_001,30,2000,4000]]);
  assert(actual.operations[0].lastWaitEnd < actual.operations[1].firstProcessStart);

  await assert.rejects(verifyRetainedPythonSeededCold({...selection,platform:'darwin-arm64'},read), /Foreign retained wheel/u);
  await assert.rejects(verifyRetainedPythonSeededCold({...selection,sqliteProfileFreezeSha256:'4'.repeat(64)},read), /Foreign archive bytes/u);
  const collectionStartPath = 'sqlite-controls/collection-start.json';
  retain(collectionStartPath,{...collectionStart,startedNs:11});
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /Foreign archive bytes.*collection-start/u);
  retain(collectionStartPath,collectionStart);
  const savedConfig = join('measurements',existing,'0-config.json');
  const config = JSON.parse(await read(savedConfig,4096) as unknown as string);
  retain(savedConfig,{...config,consumer:root});
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /foreign installation/u);
  retain(savedConfig,config);

  populate(existing,{...savedOptions,start:50});
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /preceded the SQLite freeze/u);
  populate(existing,savedOptions);
  populate(fresh,{...freshOptions,start:120});
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /overlapped another wait/u);
  populate(fresh,{...freshOptions,last:4001});
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /max exceeds 4000ms/u);
  populate(fresh,freshOptions);
  rmSync(join(archive,'measurements',fresh,'0.command.json'));
  await assert.rejects(verifyRetainedPythonSeededCold(selection,read), /0.command.json/u);

  const darwinManifest: PythonManifest = {...manifest,platform:'darwin-arm64',image_sha256:'3'.repeat(64),
    wheels:ordinaryReleaseWheels('darwin-arm64')};
  const darwinIdentity = {...sqliteIdentity,platform:darwinManifest.platform,cohortSha256:digest(darwinManifest)};
  const darwinProfile = {...profile,...darwinIdentity};
  const darwinStart = {...collectionStart,...darwinIdentity};
  const darwinCollection = {...collection,...darwinIdentity,startSha256:digest(darwinStart)};
  const darwinFreeze = {...freeze,...darwinIdentity,profileSha256:digest(darwinProfile),collectionSha256:digest(darwinCollection)};
  const darwinSelection = {...selection,...darwinIdentity,sqliteProfileSha256:digest(darwinProfile),
    sqliteProfileFreezeSha256:digest(darwinFreeze),measurementReports:{} as PythonRetention['measurementReports']};
  retain('packages/cohort/cohort.json',darwinManifest);
  retain('sqlite-profile.json',darwinProfile);
  retain('sqlite-profile-freeze.json',darwinFreeze);
  retain('sqlite-controls/collection.json',darwinCollection);
  retain('sqlite-controls/collection-start.json',darwinStart);
  populate(existing,savedOptions,darwinManifest,darwinSelection);
  populate(fresh,freshOptions,darwinManifest,darwinSelection);
  const darwin = await verifyRetainedPythonSeededCold(darwinSelection,read);
  assert.equal(darwin.platform,'darwin-arm64');
  assert.notEqual(darwin.cohortSha256,actual.cohortSha256);
  assert.deepEqual(darwin.operations,actual.operations);
  const reportPath = join('measurements',existing,'measurements.json');
  const report = JSON.parse(await read(reportPath,256 * 1024) as unknown as string);
  const foreign = join(root,'foreign-measurements',existing);
  mkdirSync(foreign,{recursive:true});
  report.seed = child(foreign,'seed','first-init',savedOptions.pidBase,reference(savedOptions.pidBase),null,2000,
    {start:savedOptions.start,venv}).observation;
  for (const file of ['seed.command.json','seed-config.json','seed-child.json']) {
    copyFileSync(join(foreign,file),join(archive,'measurements',existing,file));
  }
  retain(reportPath,report);
  darwinSelection.measurementReports[existing] = digest(report);
  await assert.rejects(verifyRetainedPythonSeededCold(darwinSelection,read), /foreign measurement directory/u);

  // Run the literal archive producer and aggregate commands on retained
  // bytes in separate roots, using the already admitted wheel selection pin.
  const paired = join(root,'retained-platforms');
  mkdirSync(paired);
  const runId = '31', attempt = '1';
  const chosen = {sourceSha,runId,attempt,producers:[
    {platform:'linux-x64',artifactId:'41',producerJobId:51,artifactDigest:'sha256:'+'6'.repeat(64)},
    {platform:'darwin-arm64',artifactId:'42',producerJobId:52,artifactDigest:'sha256:'+'7'.repeat(64)},
  ].map(producer => ({...producer,repository:'actql/actql',sourceTreeSha:'2'.repeat(40),sourceSignatureVerified:true,eventHeadSha:sourceSha,runId,
    attempt:1,artifactName:`python-wheel-acceptance-${producer.platform}-${runId}-${attempt}`}))};
  const chosenPin = digest(chosen);
  const commandEntry = new URL('./python-release-cold-archive.mjs', import.meta.url).pathname;
  const command = (...args: string[]) => {
    const result = spawnSync(process.execPath,[commandEntry,...args],{encoding:'utf8'});
    assert.ifError(result.error);
    return result;
  };
  const first = 'first-init';
  const firstReport = 'measurements/first-init/measurements.json';
  function processEnvironment(cohort: PythonManifest) {
    return {platform:cohort.platform === 'linux-x64'?'linux':'darwin',
      architecture:cohort.platform === 'linux-x64'?'x86_64':'arm64',...consumer.interpreterIdentity};
  }
  function populateFirstInit(cohort: PythonManifest,pin: PythonRetention) {
    const directory = join(archive,'measurements',first);
    mkdirSync(directory,{recursive:true});
    const fixtureSha256 = createHash('sha256').update('SELECT 1 AS id\n[{"id":1}]\n').digest('hex');
    const protocol = {adapter:'python',operation:first,fixture:'SELECT 1 AS id',
      processClock:'Immediately before process spawn through actual wait4 exit',
      runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256}};
    const environment = processEnvironment(cohort);
    const binding = {cohortSha256:pin.cohortSha256,fixtureSha256,environmentSha256:digest(environment),
      historyProtocolSha256:digest(protocol)};
    const observations = [], samples = [];
    let at = 1001;
    for (let index = 0; index < 30; index++) {
      const pid = 1000 + index, label = String(index);
      const {observation} = child(directory,label,first,pid,reference(pid),null,1,{start:at,venv});
      const {route,routeSha256,phases,command,wallNs,cpuUserUs,cpuSystemUs,cpuScope,peakRssBytes,rssScope,...raw} = observation;
      const stateId = join(directory,'new-state-' + label);
      const config = {operation:first,mode:'final',venv,consumer:consumer.sitePackages,stateId,count:1,originalRun:null,
        resultPath:join(directory,label + '-child.json')};
      publishSidecars(directory,label,raw,config,command);
      observations.push({...raw,command,wallNs,cpuUserUs,cpuSystemUs,cpuScope,peakRssBytes,rssScope});
      samples.push({...binding,pid,iteration:index,stateId,wallNs,cpuUserUs,cpuSystemUs,cpuScope,peakRssBytes,rssScope,
        publicTiming:raw.publicTiming,actualSha256:rowsSha,completed:true,verified:true});
      at = command.endedNs;
    }
    const report = {sourceSha,...binding,executionPath:'python-sdk',protocol,environment,observations,
      runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256},
      cleanup:{closed:true},installedPayloadsUnchanged:true,packageFailure:null,
      functional:{...binding,rows:[{operation:first,completed:true,expectedSha256:rowsSha,actualSha256:rowsSha}]},
      latency:[{...binding,operation:first,mode:'final',profiled:false,load:'isolated',stoppedEarly:false,samples}]};
    retain(firstReport,report);
    pin.measurementReports[first] = digest(report);
    return at;
  }
  const layout = JSON.parse(readFileSync(new URL('./fixtures/python-ordinary-operation-cases.json', import.meta.url)) as unknown as string);
  const warm = ['warm-select','warm-result','warm-status','warm-join','warm-union','warm-decimal-sum','warm-parameters','warm-unicode'];
  function populateWarm(operation: string,cohort: PythonManifest,pin: PythonRetention,startedNs: number,pid: number) {
    const member = 'measurements/' + operation + '/measurements.json';
    const directory = join(archive,'measurements',operation), stateId = join(directory,'existing-state');
    mkdirSync(directory,{recursive:true});
    const fixture = layout.queries[operation] ?? layout.seed;
    const expectedSha256 = digest(operation === 'warm-status' ? layout.statusExpected : fixture.expected);
    const protocol = {adapter:'python',operation,fixture:fixture.text,resultName:'answer',
      runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256}};
    const environment = processEnvironment(cohort);
    const fixtureSha256 = Object.hasOwn(layout.queries,operation)
      ? digest({operation,text:fixture.text,...(Object.hasOwn(fixture,'options') ? {options:fixture.options} : {}),expected:fixture.expected})
      : createHash('sha256').update('SELECT 1 AS id\n[{"id":1}]\n').digest('hex');
    const binding = {cohortSha256:pin.cohortSha256,fixtureSha256,environmentSha256:digest(environment),
      historyProtocolSha256:digest(protocol)};
    const resources = {cpuUserUs:10,cpuSystemUs:5,cpuScope:'original sample CPU',peakRssBytes:1024,rssScope:'process RSS'};
    const start = startedNs + 101, period = 1_000_000;
    const retained = operation === 'warm-result' || operation === 'warm-status';
    const seed = reference(pid);
    const status = operation === 'warm-status' ? {seedStatusRevision:23} : {};
    const samples = Array.from({length:100},(_,iteration) => {
      const startNs = start + iteration * period, endNs = startNs + period;
      return {...resources,pid,iteration,wallNs:period,actualSha256:expectedSha256,completed:true,verified:true,
        originalRun:retained ? seed : reference(pid * 1000 + iteration),
        ...(operation === 'warm-status' ? {statusRevision:status.seedStatusRevision} : {}),
        publicTiming:{kind:operation === 'warm-status' ? 'public-status' : 'public-result',startNs,
          publicReturnNs:startNs+1,observedNs:endNs,endNs}};
    });
    const closeStartNs = start + 100 * period + 10, closeEndNs = closeStartNs + 10, endNs = closeEndNs + 1;
    const raw = {pid,samples,cleanup:{closed:true},originalRun:seed,...status,
      publicTiming:{kind:'process-result-close',startNs:startedNs+5,observedNs:start-1,closeStartNs,closeEndNs,endNs}};
    const command = {pid,code:0,cwd:directory,executable:join(venv,'bin/python'),
      args:['-I','-B','/fixture/scripts/benchmark-ordinary-processes.py','--sample',join(directory,'0-config.json')],
      startedNs,processStartedNs:startedNs+1,processEndedNs:endNs+1,endedNs:endNs+2,wallNs:endNs+2-startedNs,
      cpuUserUs:resources.cpuUserUs,cpuSystemUs:resources.cpuSystemUs,cpuScope:resources.cpuScope,
      childReportedMaximumRssBytes:resources.peakRssBytes,memoryScope:resources.rssScope};
    const config = {operation,mode:'final',venv,consumer:consumer.sitePackages,stateId,count:100,originalRun:null,
      resultPath:join(directory,'0-child.json'),resultName:'answer',warmStreamBinding:{...binding,operation,mode:'final',sourceSha}};
    publishSidecars(directory,'0',raw,config,command);
    const refs = retained ? [seed] : [seed,...samples.map(sample => sample.originalRun)];
    const warmPairInventory = inventory(refs,operation === 'warm-result' ? 101 : 1,
      [layout.seed.expected,...refs.slice(1).map(() => fixture.expected)]);
    const report = {sourceSha,...binding,executionPath:'python-sdk',protocol,environment,warmPairInventory,
      runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256},
      cleanup:{closed:true},installedPayloadsUnchanged:true,packageFailure:null,
      observations:[{...raw,...resources,command,wallNs:command.wallNs+100}],
      latency:[{...binding,operation,mode:'final',profiled:false,load:'isolated',stoppedEarly:false,
        samples:samples.map(sample => ({...binding,...sample,stateId,hostId:String(pid)}))}]};
    retain(member,report);
    pin.measurementReports[operation] = digest(report);
    return command.endedNs;
  }
  const summary = {count:30,medianMs:2000,p95Ms:2000,maxMs:4000};
  const gates = Object.fromEntries([existing,fresh].map(operation => [operation,{status:'passed',summary}]));
  gates[first] = {status:'passed',summary:{count:30,medianMs:1,p95Ms:1,maxMs:1}};
  for (const operation of warm) gates[operation] = {status:'passed',summary:{count:100,medianMs:1,p95Ms:1,maxMs:1}};
  function retainPlatform(cohort: PythonManifest,pin: PythonRetention,profileRecords: SqliteProfileBundle,producer: PythonWheelProducer) {
    const {platform} = cohort;
    retain('packages/cohort/cohort.json',cohort);
    const installed = retainOrdinaryWheelInstall((member: string, value) => {
      mkdirSync(dirname(join(archive,member)),{recursive:true});
      retain(member,value);
      return digest(value);
    },cohort,pin.cohortSha256,consumer,{archiveSha256:producer.artifactDigest.slice(7)});
    pin.consumerSha256 = installed.consumerSha256;
    const {controlFiles, operations} = physicalSqliteControlSet((member: string, value) => {
      mkdirSync(dirname(join(archive,member)),{recursive:true});
      retain(member,value);
      return digest(value);
    }, {sourceSha,platform,cohortSha256:pin.cohortSha256,moduleSha256:cohort.module_sha256,
      imageSha256:cohort.image_sha256,executable:join(venv,'bin/python'),interpreterIdentity:consumer.interpreterIdentity,
      cancellation:installed.cancellation});
    const [oldProfile, oldFreeze, oldCollection, start] = profileRecords;
    const passedProfile = {...oldProfile,controlFiles,operations};
    const passedCollection = {...oldCollection,completedNs:95,controlFiles};
    const passedFreeze = {...oldFreeze,frozenNs:1000,profileSha256:digest(passedProfile),collectionSha256:digest(passedCollection)};
    pin.sqliteProfileSha256 = digest(passedProfile);
    pin.sqliteProfileFreezeSha256 = digest(passedFreeze);
    profileRecords = [passedProfile, passedFreeze, passedCollection, start];
    for (const [index,name] of ['sqlite-profile.json','sqlite-profile-freeze.json',
      'sqlite-controls/collection.json','sqlite-controls/collection-start.json'].entries()) {
      retain(name,profileRecords[index]);
    }
    const output = join(archive,'sqlite-controls/warm-status');
    const executable = join(venv,'bin/python');
    const args = ['-I','-B','/fixture/scripts/python_sqlite_status_originals.py',
      '--manifest',join(archive,'packages/cohort/cohort.json'),'--consumer',consumer.sitePackages,'--venv',venv,
      '--source',sourceSha,'--cohort-sha256',pin.cohortSha256,
      '--interpreter-sha256',consumer.interpreterIdentity.pythonExecutableSha256,'--output',output];
    const status = canonicalStatusFixture({args,executable,output,manifest:cohort,cohortSha256:pin.cohortSha256,
      interpreterIdentity:consumer.interpreterIdentity,pid:600,hash:body => createHash('sha256').update(body).digest('hex')});
    for (const [file,bytes] of Object.entries(status)) writeFileSync(join(output,file),bytes);
    const firstEnded = populateFirstInit(cohort,pin);
    populate(existing,{...savedOptions,start:firstEnded + 10},cohort,pin);
    populate(fresh,freshOptions,cohort,pin);
    let warmStart = 200_000_000_000;
    for (const [index, operation] of warm.entries()) {
      warmStart = populateWarm(operation,cohort,pin,warmStart+10,2000+index);
    }
    retain('python-wheel-producers.json',chosen);
    const assessment = {purpose:'python-release-performance',latencyProfile:'python-v0.0.3-public',sourceSha,platform,
      cohortSha256:pin.cohortSha256,status:'passed',fullPerformanceAccepted:true,sqliteProfileSha256:pin.sqliteProfileSha256,
      failures:[],missing:[],measurementReports:pin.measurementReports,gates,
      runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256}};
    retain('assessment.json',assessment);
    return assessment;
  }
  for (const [cohort,pin,records,producer] of [
    [manifest,selection,[profile,freeze,collection,collectionStart],chosen.producers[0]],
    [darwinManifest,darwinSelection,[darwinProfile,darwinFreeze,darwinCollection,darwinStart],chosen.producers[1]],
  ] as const) {
    const {platform} = cohort;
    const assessment = retainPlatform(cohort,pin,records,producer);
    if (platform === 'linux-x64') {
      retain('assessment.json',{...assessment,status:'incomplete',fullPerformanceAccepted:false});
      const refused = command('seal',archive,sourceSha,chosenPin,platform);
      assert.equal(refused.status,1);
      assert.match(refused.stderr,/Missing the full passed Python release assessment/u);
      retain('assessment.json',assessment);
      const report = JSON.parse(await read(firstReport,4 * 1024 * 1024) as unknown as string);
      const changed = structuredClone(report);
      changed.latency[0].samples[0].wallNs++;
      retain(firstReport,changed);
      retain('assessment.json',{...assessment,measurementReports:{...assessment.measurementReports,[first]:digest(changed)}});
      const rawMismatch = command('seal',archive,sourceSha,chosenPin,platform);
      assert.equal(rawMismatch.status,1);
      assert.match(rawMismatch.stderr,/sample differs from original wallNs/u);
      retain(firstReport,report);
      retain('assessment.json',assessment);
      const member = 'measurements/warm-status/measurements.json';
      const original = JSON.parse(await read(member,4 * 1024 * 1024) as unknown as string);
      const changedWarm = structuredClone(original);
      changedWarm.latency[0].samples[0].wallNs++;
      retain(member,changedWarm);
      retain('assessment.json',{...assessment,measurementReports:{...assessment.measurementReports,'warm-status':digest(changedWarm)}});
      const foreignSample = command('seal',archive,sourceSha,chosenPin,platform);
      assert.equal(foreignSample.status,1);
      assert.match(foreignSample.stderr,/warm report differs from original child sample 0/u);
      retain(member,original);
      retain('assessment.json',assessment);
    }
    const sealed = command('seal',archive,sourceSha,chosenPin,platform);
    assert.equal(sealed.status,0,sealed.stderr);
    const indexed = JSON.parse(sealed.stdout);
    assert.equal(Object.keys(indexed.files).length,339);
    for (const file of ['canonical-status-control.json','control-child.json','control.command.json','control.stdout','control.stderr']) {
      const member = 'sqlite-controls/warm-status/'+file;
      assert.equal(indexed.files[member],createHash('sha256').update(readFileSync(join(archive,member))).digest('hex'));
    }
    for (const file of pythonCancellationPhaseFiles) {
      const member = 'packages/'+file;
      assert.equal(indexed.files[member],createHash('sha256').update(readFileSync(join(archive,member))).digest('hex'));
    }
    for (const operation of ['warm-status','warm-result']) {
      const member = `sqlite-controls/${operation}/policy.json`;
      assert.equal(indexed.files[member],createHash('sha256').update(readFileSync(join(archive,member))).digest('hex'));
    }
    assert.deepEqual(indexed.operations.map((operation: {operation: string}) => operation.operation),[first,existing,fresh,...warm]);
    assert(indexed.operations[0].lastWaitEnd < indexed.operations[1].firstProcessStart);
    assert.equal(indexed.platform,platform);
    const duplicate = command('seal',archive,sourceSha,chosenPin,platform);
    assert.equal(duplicate.status,1);
    assert.match(duplicate.stderr,/EEXIST/u);
    cpSync(archive,join(paired,platform),{recursive:true});
    rmSync(join(archive,'cold-originals.json'));
  }
  const verify = (pin = chosenPin) => command('verify-pair',paired,sourceSha,pin);
  const verified = verify();
  assert.equal(verified.status,0,verified.stderr);
  assert.deepEqual(JSON.parse(verified.stdout).platforms.map((item: {platform: string}) => item.platform),['linux-x64','darwin-arm64']);
  const statusDirectory = join(paired,'linux-x64','sqlite-controls','warm-status');
  const rawStatus = join(statusDirectory,'control.command.json');
  const originalStatus = readFileSync(rawStatus);
  const changedStatus = JSON.parse(originalStatus as unknown as string);
  changedStatus.args[changedStatus.args.indexOf('--consumer')+1] += '-foreign';
  writeFileSync(rawStatus,JSON.stringify(changedStatus));
  const foreignStatus = verify();
  assert.equal(foreignStatus.status,1,foreignStatus.stderr);
  assert.match(foreignStatus.stderr,/Foreign original Status child arguments/u);
  writeFileSync(rawStatus,originalStatus);
  const childStatus = join(statusDirectory,'control-child.json');
  const originalChild = readFileSync(childStatus);
  writeFileSync(childStatus,Buffer.concat([originalChild,Buffer.from('\n')]));
  const foreignChild = verify();
  assert.equal(foreignChild.status,1,foreignChild.stderr);
  assert.match(foreignChild.stderr,/Original Status control escaped/u);
  writeFileSync(childStatus,originalChild);
  // Exercise final pair admission through its real emitted CLI. The full-
  // assessor child is isolated to this fixture and verifies every forwarded
  // archive input before returning the synthetic assessment.
  const outputTooling = join(root,'final-pair-tooling');
  mkdirSync(outputTooling);
  const tooling = realpathSync(outputTooling);
  for (const file of ['python-release-candidate.mjs','python-release-cold-archive.mjs','python-release-parity-stage.mjs',
    'ordinary-parity-stage.mjs','ci-artifact-reader.mjs','operation-performance-python-seeded-cold.mjs',
    'operation-performance-sample-summary.mjs','python-release-latency-policy.mjs',
    'python-performance-artifact.mjs','release-version.mjs','local-sqlite-format.json','fixtures']) {
    cpSync(new URL('./'+file,import.meta.url),join(tooling,file),{recursive:true});
  }
  mkdirSync(join(tooling,'node_modules'));
  symlinkSync(dirname(createRequire(import.meta.url).resolve('yaml/package.json')),join(tooling,'node_modules/yaml'),'dir');
  const assessmentExit = join(tooling,'operation-performance.mjs');
  writeFileSync(assessmentExit,`
    import assert from 'node:assert/strict';
    import {readFileSync} from 'node:fs';
    import {createHash} from 'node:crypto';
    import {dirname,join} from 'node:path';
    const [mode,staging,...flags] = process.argv.slice(2);
    assert.equal(mode,'--python-release');
    const root=dirname(dirname(staging));
    const profile = join(root,'sqlite-profile.json');
    assert.deepEqual(flags,['--platform',root.split('/').at(-1),'--measurements',join(root,'measurements'),
      '--sqlite-controls',join(root,'sqlite-controls'),'--sqlite-profile',profile,'--sqlite-profile-sha256',
      createHash('sha256').update(readFileSync(profile)).digest('hex'),
      '--saved-run-history',join(root,'diagnostic-saved-run-history')]);
    const assessment = JSON.parse(readFileSync(join(root,'assessment.json'),'utf8'));
    if (process.env.ACTQL_TEST_GATE_REPLAY === 'missing') process.exit(2);
    if (process.env.ACTQL_TEST_GATE_REPLAY === 'different') assessment.fullPerformanceAccepted = false;
    console.log(JSON.stringify(assessment));`);
  const companion = {sourceSha,cohort:{packageVersion:'0.0.3'}};
  const nodePin = {id:61,archiveSha256:'8'.repeat(64),manifestSha256:digest({...companion,diagnosticFixture:'node'})};
  const nativePin = {id:62,archiveSha256:'9'.repeat(64),manifestSha256:digest({...companion,diagnosticFixture:'native'})};
  const rc = {run:83,attempt:2};
  const witnessSha = '5'.repeat(64);
  const facades = ['node','native','python-sync','python-async'];
  const rawSha = (value: string | Uint8Array) => createHash('sha256').update(value).digest('hex');
  function retainReleaseEvidence(cohort: PythonManifest,producer: PythonWheelProducer) {
    const platformRoot = join(paired,cohort.platform);
    const writeOriginal = (name: string,value: unknown) => {
      const path = join(platformRoot,name);
      mkdirSync(dirname(path),{recursive:true});
      write(path,value);
    };
    const manifests = {node:nodePin.manifestSha256,native:nativePin.manifestSha256,python:digest(cohort)};
    const artifacts = {node:{...nodePin,...rc},native:{...nativePin,...rc},
      python:{id:Number(producer.artifactId),archiveSha256:producer.artifactDigest.slice(7),
        manifestSha256:manifests.python,run:Number(runId),attempt:Number(attempt)}};
    const custody = {kind:'release-ordinary-parity-custody/1',source:sourceSha,...rc,packageVersion:'0.0.3',
      pythonSelectionSha256:chosenPin,artifacts};
    const custodySha256 = digest(custody);
    const artifactOrigin = {...custody,custodySha256,artifacts:Object.entries(artifacts).map(([family,input]) => {
      const {id,...other}=input; return {family,artifactId:id,...other};
    })};
    const {producerReportSha256,consumerReportSha256} = JSON.parse(readFileSync(join(platformRoot,'consumer.json'),'utf8'));
    const observations = facades.map((facade,index) => {
      const common = {facade,resultName:facade==='node'?'main':'answer',runDefinitionCid:oid(100+index),
        originalResultManifestCid:oid(200+index),requestSha256:witnessSha,observationSha256:witnessSha};
      if (facade==='native') return {...common,observations:['open','start-wait','saved-0'].map((label,id) =>
        ({label,pid:301+id,stdoutSha256:witnessSha,stderrSha256:witnessSha,firstClose:true})),
        acknowledgements:[oid(601),oid(602)]};
      return {...common,observations:['fresh','saved'].map((phase,id) => ({phase,pid:801+id,firstClose:true,
        ack:oid(901+id),observationSha:witnessSha,waitSha:witnessSha}))};
    });
    writeOriginal('parity-stage/custody.json',custody);
    writeOriginal('parity-stage/node/release.json',{...companion,diagnosticFixture:'node'});
    writeOriginal('parity-stage/native/release.json',{...companion,diagnosticFixture:'native'});
    writeOriginal('parity-stage/staging.json',{sourceSha,node:{kind:'release',manifestSha256:manifests.node},
      native:{manifestSha256:manifests.native},python:{manifestSha256:manifests.python,
        interpreter:join(venv,'bin/python'),consumer:consumer.sitePackages,packageVersion:'0.0.3',
        interpreterIdentity:consumer.interpreterIdentity,runtime:{moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256}}});
    writeOriginal('parity-stage-result.json',{custodySha256,origin:artifactOrigin,producerPipReportSha256:producerReportSha256});
    writeOriginal('public-parity/release-parity.json',{kind:'actql-ordinary-release-select-one/0.1',sourceSha,artifactOrigin,
      manifests,registryCloseReturned:true,fixtureSqlSha256:rawSha('SELECT 1 AS n'),rowSha256:rawSha('{"n":1}\n'),rowBytes:8,
      observations,pythonDependencies:{originalPipReportSha256:producerReportSha256,installedPipReportSha256:consumerReportSha256}});
  }
  for (const [cohort,producer] of [[manifest,chosen.producers[0]],[darwinManifest,chosen.producers[1]]] as const)
    retainReleaseEvidence(cohort,producer);
  const releaseRoot = join(root,'original-gate-b');
  const originalPlatform = join(paired,'linux-x64');
  const gateStaging = join(originalPlatform,'parity-stage/staging.json');
  const gateMeasurements = join(releaseRoot,'measurements');
  mkdirSync(join(releaseRoot,'packages/cohort'),{recursive:true});
  mkdirSync(gateMeasurements);
  copyFileSync(join(originalPlatform,'packages/cohort/cohort.json'),join(releaseRoot,'packages/cohort/cohort.json'));
  for (const operation of [first,existing,fresh,'warm-select','warm-parameters','warm-status','warm-result']) {
    cpSync(join(originalPlatform,'measurements',operation),join(gateMeasurements,operation),{recursive:true});
  }
  const assessRelease = () => spawnSync(process.execPath,[entry,'--python-release',gateStaging,
    '--platform','linux-x64','--measurements',gateMeasurements],{encoding:'utf8'});
  const parsedGate = (result: import('node:child_process').SpawnSyncReturns<string>) => {
    assert.ifError(result.error);
    assert.equal(result.status,1,result.stderr);
    return JSON.parse(result.stdout);
  };
  const partial = parsedGate(assessRelease());
  assert.equal(partial.purpose,'python-release-performance');
  assert.equal(partial.fullPerformanceAccepted,false);
  for (const operation of [existing,fresh]) {
    const gate = partial.gates[operation];
    assert.equal(gate.process.status,'passed',JSON.stringify(gate.process));
    assert.equal(gate.coldProcessReceipts.status,'passed',JSON.stringify(gate.coldProcessReceipts.failures));
    assert.equal(partial.publicLatency.operations[operation].status,'passed');
    assert.deepEqual([gate.target.samples,gate.target.p95Ms,gate.target.maxMs],[30,2000,4000]);
  }
  for (const [operation,count,p95,max] of [[first,30,5000,8000],['warm-select',100,1000,2000],
    ['warm-parameters',100,1000,2000],['warm-status',100,500,1000],['warm-result',100,500,1000]]) {
    const gate = partial.gates[operation];
    assert.equal(gate.process.status,'passed',JSON.stringify(gate.process));
    assert.deepEqual([gate.target.samples,gate.target.p95Ms,gate.target.maxMs],[count,p95,max]);
  }
  assert.equal(partial.gates[first].coldProcessReceipts.status,'passed');
  assert.equal(partial.publicLatency.operations[first].status,'passed');
  assert.equal(partial.gates['warm-select'].warmSampleStream.status,'incomplete');
  assert(partial.missing.some((reason: string) => reason.includes('SQLite comparison profile')));
  for (const name of ['structure','history','chunks','boundaries']) {
    assert.notEqual(partial.diagnosticGates[name].status,'passed');
  }
  const originalColdPath = join(gateMeasurements,existing,'measurements.json');
  const originalCold = JSON.parse(readFileSync(originalColdPath,'utf8'));
  const foreignStore = structuredClone(originalCold);
  foreignStore.coldExistingInventory.publicationStore.inode = '999';
  write(originalColdPath,foreignStore);
  const foreignStoreGate = parsedGate(assessRelease());
  assert.equal(foreignStoreGate.fullPerformanceAccepted,false);
  assert.match(foreignStoreGate.gates[existing].process.failures.join(' '),/Original Run and Publication Store binding differs/u);
  write(originalColdPath,originalCold);
  const originalWaitPath = join(gateMeasurements,fresh,'0.command.json');
  const originalWait = JSON.parse(readFileSync(originalWaitPath,'utf8'));
  write(originalWaitPath,{...originalWait,code:1});
  const foreignWaitGate = parsedGate(assessRelease());
  assert.equal(foreignWaitGate.fullPerformanceAccepted,false);
  assert.match(foreignWaitGate.gates[fresh].process.failures.join(' '),/Original parent wait bytes disagree/u);

  for (const [operation, mutate, reason] of [
    ['warm-select',(sample, child) => {sample.originalRun = child.originalRun;},/reused an original Run/u],
    ['warm-status',sample => {sample.statusRevision++;},/changed the original Status revision/u],
  ] satisfies [string, (sample: {originalRun: PythonRunReference; statusRevision: number},
    child: {originalRun: PythonRunReference}) => void, RegExp][]) {
    const directory = join(gateMeasurements,operation);
    const reportPath = join(directory,'measurements.json'), childPath = join(directory,'0-child.json');
    const report = JSON.parse(readFileSync(reportPath,'utf8')), child = JSON.parse(readFileSync(childPath,'utf8'));
    mutate(child.samples[0],child);
    report.observations[0].samples[0] = child.samples[0];
    Object.assign(report.latency[0].samples[0],child.samples[0]);
    write(childPath,child);
    write(reportPath,report);
    assert.match(parsedGate(assessRelease()).gates[operation].process.failures.join(' '),reason);
  }

  const resultReportPath = join(gateMeasurements,'warm-result','measurements.json');
  const resultReport = JSON.parse(readFileSync(resultReportPath,'utf8'));
  for (const [mutate,reason] of [
    [pair => {pair.publicationStore = pair.store;},/reused one physical file/u],
    [pair => {pair.acknowledgements[0].deliveredSha256 = '0'.repeat(64);},/differs from the original typed Result/u],
    [pair => {const entries = pair.acknowledgements[0].attempts; entries[1] = entries[0];},/Reused terminal delivery custody/u],
  ] satisfies [(pair: ReturnType<typeof inventory>) => void, RegExp][]) {
    const changed = structuredClone(resultReport);
    mutate(changed.warmPairInventory);
    write(resultReportPath,changed);
    assert.match(parsedGate(assessRelease()).gates['warm-result'].process.failures.join(' '),reason);
  }
  write(resultReportPath,resultReport);

  const unavailableControls = join(releaseRoot,'sqlite-controls');
  mkdirSync(unavailableControls);
  const emptyProfile = join(releaseRoot,'sqlite-profile.json');
  const freezeControls = () => spawnSync(process.execPath,[entry,'--freeze-python-sqlite-profile',gateStaging,
    '--platform','linux-x64','--sqlite-controls',unavailableControls,'--output',emptyProfile],{encoding:'utf8'});
  const unfrozen = parsedGate(freezeControls());
  assert.equal(unfrozen.purpose,'python-sqlite-comparison-profile');
  assert.equal(unfrozen.status,'incomplete');
  assert.equal(unfrozen.missing.length,8);
  assert.deepEqual(JSON.parse(readFileSync(emptyProfile,'utf8')),unfrozen);
  const noOverwrite = freezeControls();
  assert.equal(noOverwrite.status,2,noOverwrite.stdout);
  assert.match(noOverwrite.stderr,/EEXIST/u);

  const pairEnv = {...process.env,GITHUB_RUN_ID:String(rc.run),GITHUB_RUN_ATTEMPT:String(rc.attempt),
    NODE_ARTIFACT_ID:String(nodePin.id),NODE_ARTIFACT_DIGEST:nodePin.archiveSha256,NODE_MANIFEST_SHA256:nodePin.manifestSha256,
    NATIVE_ARTIFACT_ID:String(nativePin.id),NATIVE_ARTIFACT_DIGEST:nativePin.archiveSha256,NATIVE_MANIFEST_SHA256:nativePin.manifestSha256};
  const finalPair = (env = {}) => spawnSync(process.execPath,[join(tooling,'python-release-candidate.mjs'),
    'verify-pair',paired,sourceSha,'0.0.3',chosenPin],{encoding:'utf8',env:{...pairEnv,...env}});
  const frozen = finalPair();
  assert.equal(frozen.status,0,frozen.stderr);
  const publication = JSON.parse(frozen.stdout);
  assert.deepEqual(publication.platforms.map((platform: {platform: string;producerArtifactId: string;producerJobId: number}) => [platform.platform,platform.producerArtifactId,platform.producerJobId]),
    [['linux-x64','41',51],['darwin-arm64','42',52]]);
  assert.equal(publication.publishWheels.length,4);
  assert.deepEqual(publication.publishWheelOrigins.map((item: {members: readonly unknown[]}) => item.members.length),[2,2,1,1]);
  const {readPythonReleasePair} = await import('./release-python-wheel-pair.mjs');
  const releaseSet = readPythonReleasePair(Buffer.from(frozen.stdout),sourceSha,'0.0.3',
    {ecosystem:'pypi',platforms:['linux-x64','darwin-arm64'],packages:['actql-sdk','actql-local-runtime','actql']} as Parameters<typeof readPythonReleasePair>[3]);
  assert.deepEqual(releaseSet.wheels.map(wheel => wheel.distribution),['actql-sdk','actql-local-runtime','actql-local-runtime','actql']);
  assert.deepEqual(releaseSet.receipts.map(receipt => receipt.producerArtifactId),['41','42']);
  const wrongCompanion = finalPair({NATIVE_ARTIFACT_ID:'77'});
  assert.equal(wrongCompanion.status,1);
  assert.match(wrongCompanion.stderr,/Foreign original RC companion or ordinary wheel artifact/u);
  const cannotReplay = finalPair({ACTQL_TEST_GATE_REPLAY:'missing'});
  assert.equal(cannotReplay.status,1);
  assert.equal(cannotReplay.stdout,'');
  assert.match(cannotReplay.stderr,/Cannot replay full original Gate B/u);
  const changedReplay = finalPair({ACTQL_TEST_GATE_REPLAY:'different'});
  assert.equal(changedReplay.status,1);
  assert.match(changedReplay.stderr,/Full Gate B differs/u);
  const retainedParity = join(paired,'darwin-arm64/public-parity/release-parity.json');
  const originalParity = readFileSync(retainedParity);
  const damaged = JSON.parse(originalParity as unknown as string);
  damaged.observations[1].observations[2].firstClose = false;
  write(retainedParity,damaged);
  const missingClose = finalPair();
  assert.equal(missingClose.status,1);
  assert.match(missingClose.stderr,/Missing original release parity first close/u);
  writeFileSync(retainedParity,originalParity);
  const stagedManifest = join(paired,'linux-x64/parity-stage/staging.json');
  const originalStaged = readFileSync(stagedManifest);
  const replacedRuntime = JSON.parse(originalStaged as unknown as string);
  replacedRuntime.python.runtime.imageSha256 = 'e'.repeat(64);
  write(stagedManifest,replacedRuntime);
  const otherRuntime = finalPair();
  assert.equal(otherRuntime.status,1);
  assert.match(otherRuntime.stderr,/Foreign staged Python Wasm or AOT image/u);
  writeFileSync(stagedManifest,originalStaged);

  const foreignPin = verify('1'.repeat(64));
  assert.equal(foreignPin.status,1);
  assert.match(foreignPin.stderr,/Foreign authenticated Python wheel selection bytes/u);
  const linuxArchive = join(paired,'linux-x64');
  for (const [member, expected] of [
    ['packages/acceptance.json',/Foreign original ordinary wheel acceptance bytes/u],
    ['packages/pip-report.json',/Foreign original producer pip report/u],
    ['consumer/pip-report.json',/Foreign original consumer pip report/u],
  ] as const) {
    const selected = join(linuxArchive,member);
    const bytes = readFileSync(selected);
    rmSync(selected);
    const missingInstallMember = verify();
    assert.equal(missingInstallMember.status,1);
    assert.match(missingInstallMember.stderr,new RegExp(member,'u'));
    writeFileSync(selected,Buffer.concat([bytes,Buffer.from('\n')]));
    const changedInstallMember = verify();
    assert.equal(changedInstallMember.status,1);
    assert.match(changedInstallMember.stderr,expected);
    writeFileSync(selected,bytes);
  }
  const pip = join(linuxArchive,'consumer/pip-report.json'), originalPip = readFileSync(pip);
  const installation = join(linuxArchive,'consumer.json'), originalInstallation = readFileSync(installation);
  for (const [modify, expected] of [
    [report => {report.install.at(-1)!.download_info.archive_info.hashes.sha256 = '8'.repeat(64);}, /different wheel dependency closure/u],
    [report => {report.install[0].download_info.url = 'file:///different/actql_other.whl';}, /installed a different ActQL wheel/u],
    [report => {report.install.push(report.install.at(-1)!);}, /Duplicate or invalid original pip wheel name/u],
    [report => {report.environment.sys_platform = 'darwin';}, /Foreign or incomplete original consumer pip report/u],
  ] satisfies [(report: {install: {download_info: {url: string; archive_info: {hashes: {sha256: string}}}}[];
    environment: {sys_platform: string}}) => void, RegExp][]) {
    const changedPip = JSON.parse(originalPip as unknown as string);
    modify(changedPip);
    write(pip,changedPip);
    write(installation,{...JSON.parse(originalInstallation as unknown as string),consumerReportSha256:digest(changedPip)});
    const refusal = verify();
    assert.equal(refusal.status,1);
    assert.match(refusal.stderr,expected);
  }
  writeFileSync(pip,originalPip);
  writeFileSync(installation,originalInstallation);
  const firstWait = join(paired,'linux-x64','measurements',first,'0.command.json');
  const originalFirstWait = readFileSync(firstWait);
  const changedFirstWait = JSON.parse(originalFirstWait as unknown as string);
  changedFirstWait.processEndedNs++;
  write(firstWait,changedFirstWait);
  const foreignWait = verify();
  assert.equal(foreignWait.status,1);
  assert.match(foreignWait.stderr,/initialization report differs from its original wait/u);
  rmSync(firstWait);
  const missingFirstWait = verify();
  assert.equal(missingFirstWait.status,1);
  assert.match(missingFirstWait.stderr,/first-init.*0.command.json/u);
  writeFileSync(firstWait,originalFirstWait);
  const warmChild = join(paired,'darwin-arm64','measurements','warm-status','0-child.json');
  const originalWarmChild = readFileSync(warmChild);
  rmSync(warmChild);
  const unrecordedHost = verify();
  assert.equal(unrecordedHost.status,1);
  assert.match(unrecordedHost.stderr,/warm-status.*0-child.json/u);
  writeFileSync(warmChild,originalWarmChild);
  const originalControl = join(paired,'darwin-arm64','sqlite-controls','warm-result','physical-owner-replay.json');
  const originalControlBytes = readFileSync(originalControl);
  writeFileSync(originalControl,Buffer.concat([originalControlBytes,Buffer.from('\n')]));
  const changedControl = verify();
  assert.equal(changedControl.status,1);
  assert.match(changedControl.stderr,/Foreign physical SQLite observation bytes: warm-result/u);
  rmSync(originalControl);
  const missingControl = verify();
  assert.equal(missingControl.status,1);
  assert.match(missingControl.stderr,/physical-owner-replay.json/u);
  writeFileSync(originalControl,originalControlBytes);
  const originalPolicy = join(paired,'darwin-arm64','sqlite-controls','warm-result','policy.json');
  const originalPolicyBytes = readFileSync(originalPolicy);
  writeFileSync(originalPolicy,Buffer.concat([originalPolicyBytes,Buffer.from('\n')]));
  const changedPolicy = verify();
  assert.equal(changedPolicy.status,1);
  assert.match(changedPolicy.stderr,/Foreign Account policy receipt bytes: warm-result/u);
  rmSync(originalPolicy);
  const missingPolicy = verify();
  assert.equal(missingPolicy.status,1);
  assert.match(missingPolicy.stderr,/warm-result.*policy.json/u);
  writeFileSync(originalPolicy,originalPolicyBytes);
  const archivePath = join(paired,'darwin-arm64','archive.json');
  const archiveBytes = readFileSync(archivePath);
  const changedCancellation = JSON.parse(archiveBytes as unknown as string);
  changedCancellation.producerCancellation.phases['async-cancellation-resume.stdout'] = 'a'.repeat(64);
  write(archivePath,changedCancellation);
  const foreignCancellation = verify();
  assert.equal(foreignCancellation.status,1);
  assert.match(foreignCancellation.stderr,/Foreign selected wheel cancellation binding/u);
  writeFileSync(archivePath,archiveBytes);
  const archivedConfig = join(paired,'darwin-arm64','measurements',fresh,'0-config.json');
  const configBytes = readFileSync(archivedConfig);
  writeFileSync(archivedConfig,Buffer.concat([configBytes,Buffer.from('\n')]));
  const altered = verify();
  assert.equal(altered.status,1);
  assert.match(altered.stderr,/original membership or bytes changed: darwin-arm64/u);
  rmSync(archivedConfig);
  const missing = verify();
  assert.equal(missing.status,1);
  assert.match(missing.stderr,/0-config.json/u);

  function verifyForeignDarwin(cohort: PythonManifest, expected: RegExp) {
    const foreign = {cohortSha256:digest(cohort)};
    const foreignProfile = {...darwinProfile,...foreign};
    const foreignStart = {...darwinStart,...foreign};
    const foreignCollection = {...darwinCollection,...foreign,startSha256:digest(foreignStart)};
    const foreignFreeze = {...darwinFreeze,...foreign,profileSha256:digest(foreignProfile),
      collectionSha256:digest(foreignCollection)};
    const selection = {...darwinSelection,...foreign,sqliteProfileSha256:digest(foreignProfile),
      sqliteProfileFreezeSha256:digest(foreignFreeze),measurementReports:{} as PythonRetention['measurementReports']};
    retainPlatform(cohort,selection,[foreignProfile,foreignFreeze,foreignCollection,foreignStart],chosen.producers[1]);
    const sealed = command('seal',archive,sourceSha,chosenPin,'darwin-arm64');
    assert.equal(sealed.status,0,sealed.stderr);
    rmSync(join(paired,'darwin-arm64'),{recursive:true,force:true});
    cpSync(archive,join(paired,'darwin-arm64'),{recursive:true});
    rmSync(join(archive,'cold-originals.json'));
    const refused = verify();
    assert.equal(refused.status,1);
    assert.match(refused.stderr,expected);
  }
  verifyForeignDarwin({...darwinManifest,core_abi:darwinManifest.core_abi+1}, /does not share the approved Wasm and ABI/u);
  verifyForeignDarwin({...darwinManifest,wheels:darwinManifest.wheels.map(item =>
    item.distribution === 'actql-sdk' ? {...item,sha256:'9'.repeat(64)} : item)},
  /uses a different shared actql-sdk wheel/u);
});

test('Python release collection launches each original operation only after the same passed physical SQLite control population', t => {
  const platform = ({darwin: {'arm64':'darwin-arm64'}, linux: {'x64':'linux-x64'}} as
    Partial<Record<NodeJS.Platform, Partial<Record<NodeJS.Architecture, PythonManifest['platform']>>>>)[process.platform]?.[process.arch];
  if (!platform) {t.skip('requires an ordinary release runner architecture'); return;}
  const root = realpathSync(mkdtempSync(join(tmpdir(),'actql-python-rc-measurements-')));
  t.after(() => rmSync(root,{recursive:true,force:true}));
  const sourceSha = 'a'.repeat(40);
  const sha = (body: string | Uint8Array) => createHash('sha256').update(body).digest('hex');
  function original(member: string, value: unknown) {
    const file = join(root,member);
    mkdirSync(dirname(file),{recursive:true});
    const bytes = Buffer.from(JSON.stringify(value));
    writeFileSync(file, bytes);
    return sha(bytes);
  }
  const venv = join(root,'consumer','venv'), executable = join(venv,'bin','python');
  const sitePackages = join(venv,'lib','python3.12','site-packages');
  const replayLog = join(root,'launches.jsonl');
  const selectedClock = join(root,'test-clock.txt');
  const statusMutation = join(root,'status-mutation.txt');
  mkdirSync(join(venv,'bin'),{recursive:true});
  mkdirSync(sitePackages,{recursive:true});
  // Stub process only. The fixtures execute the real dispatcher's CLI and
  // record its original arguments without taking synthetic performance samples.
  const pythonStub = join(root,'probe.cjs');
  const interpreterSource = `#!/bin/sh\nexec "${process.execPath}" "${pythonStub}" "$@"\n`;
  writeFileSync(executable,interpreterSource,{mode:0o700});
  writeFileSync(pythonStub,`
    const fs = require('node:fs');
    const args = process.argv.slice(2);
    if (args[2] === '-c') {
      if (args.join(' ') !== '-I -B -c import time; print(time.perf_counter_ns())') process.exit(2);
      process.stdout.write(fs.readFileSync(${JSON.stringify(selectedClock)}));
      process.exit(0);
    }
    if (args[2].endsWith('/python_sqlite_status_originals.py')) {
      const crypto = require('node:crypto');
      const value = flag => args[args.indexOf(flag) + 1];
      const output = value('--output'), manifest = JSON.parse(fs.readFileSync(value('--manifest')));
      fs.writeFileSync(output + '.args.json', JSON.stringify(args));
      fs.mkdirSync(output);
      const mutationPath = ${JSON.stringify(statusMutation)};
      const mutation = fs.existsSync(mutationPath) ? fs.readFileSync(mutationPath,'utf8') : '';
      const fixture = (${canonicalStatusFixture.toString()})({
        args,executable:${JSON.stringify(executable)},output,manifest,cohortSha256:value('--cohort-sha256'),
        interpreterIdentity:{python:'3.12.12',pythonExecutableSha256:value('--interpreter-sha256')},pid:process.pid,
        hash:body => crypto.createHash('sha256').update(body).digest('hex'),mutation});
      for (const [member,bytes] of Object.entries(fixture)) fs.writeFileSync(output+'/'+member,bytes);
      process.exit(0);
    }
    if (args[2].endsWith('/collect-python-result-policy.py')) {
      const out = args[args.indexOf('--output') + 1];
      fs.writeFileSync(out + '.args.json', JSON.stringify(args));
      fs.writeFileSync(out, '{}');
      process.exit(0);
    }
    if (args.includes('--boundary-diagnostic')) {
      const path = require('node:path'), crypto = require('node:crypto');
      const value = flag => args[args.indexOf(flag) + 1];
      const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
      const original = fs.readFileSync(value('--manifest')), manifest = JSON.parse(original);
      const output = value('--output'), warmSelect = value('--operation') === 'warm-select';
      const name = warmSelect ? 'publication-reply-loss' : 'saved-continuation';
      const fixture = warmSelect ? 'python-local-public-success-abi.py' : 'python-local-saved-continuation.py';
      const state = path.join(output,'state'), source = value('--source');
      const selected = warmSelect ? [source,state,'installed-commit-unknown'] : [state,'--installed-continuation',source];
      const protocol = {kind:'installed-python-publication-reply-loss/1',facade:'AsyncClient',resultName:'answer',
        fixture:'WITH seed AS (SELECT 41 AS n) FROM seed |> SELECT n |> RESULT answer'};
      const originalRun = {namespaceId:'local',authorityScopeCid:'sha256:'+'a'.repeat(64),runDefinitionCid:'sha256:'+'b'.repeat(64)};
      const observed = {pid:process.pid, source,module:manifest.module_sha256,image:manifest.image_sha256,boundary:{protocol},
        originalPublicationWrites:1,atomicPrecommitObservations:1,
        publication:[{sqliteTransactionOpen:false,retainedOriginal:true,sameUnknown:true,outcome:'LocalStorageCommitUnknown'}],
        reissued:[],originalRun,savedRun:originalRun,terminal:'succeeded',savedTerminal:'succeeded',
        liveResult:[{n:41}],savedResult:[{n:41}],firstClose:true,savedClose:true};
      const stdout = JSON.stringify(observed)+'\\n', stderr = '';
      const wait = {pid:process.pid,code:0,executable:${JSON.stringify(executable)},cwd:output,
        args:['-I','-B',path.join(path.dirname(args[2]),'fixtures',fixture),...selected],stdout,stderr};
      fs.mkdirSync(output);
      fs.writeFileSync(output+'/launched.json',JSON.stringify(args));
      fs.writeFileSync(output+'/'+name+'.stdout',stdout);
      fs.writeFileSync(output+'/'+name+'.stderr',stderr);
      fs.writeFileSync(output+'/'+name+'.command.json',JSON.stringify(wait));
      fs.writeFileSync(output+'/diagnostics.json',JSON.stringify({boundaries:{sourceSha:source,cohortSha256:sha(original),
        environmentSha256:'e'.repeat(64),historyProtocolSha256:sha(JSON.stringify(protocol)),protocol,processPid:process.pid,observed}}));
      process.exit(0);
    }
    if (args.includes('--transport-diagnostic')) {
      const path = require('node:path'), crypto = require('node:crypto');
      const value = flag => args[args.indexOf(flag) + 1];
      const sha = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
      const rawManifest = fs.readFileSync(value('--manifest')), manifest = JSON.parse(rawManifest);
      const root = path.dirname(path.dirname(args[2])), output = value('--output'), source = value('--source');
      const name = value('--transport-diagnostic'), saved = name === 'public-saved-stream';
      const executable = ${JSON.stringify(executable)}, linux = manifest.platform === 'linux-x64';
      const environment = {platform:linux?'linux':'darwin',architecture:linux?'x86_64':'arm64',python:'3.12.12',
        pythonExecutableSha256:sha(fs.readFileSync(executable))};
      const base = {sourceSha:source,cohortSha256:sha(rawManifest),environment};
      const identity = {source,pid:process.pid,module:manifest.module_sha256,image:manifest.image_sha256};
      const sizes = [1024,16384,262144], chunkBytes = 16384;
      const bulk = count => Array.from({length:Math.ceil(count/chunkBytes)},(_,i) => {
        const len = Math.min(chunkBytes,count-i*chunkBytes);
        return [i*chunkBytes,len,len];
      });
      fs.mkdirSync(output);
      let selected, events, observation;
      if (saved) {
        selected = [path.join(root,'scripts/fixtures/python-local-saved-continuation.py'),
          path.join(output,'state'),'--observe-public-stream',source];
        const attempt = {...base,operation:'warm-result',interpreter:executable};
        fs.writeFileSync(path.join(output,'attempt.json'),JSON.stringify(attempt));
        const processInfo = {...identity,phase:'installed',scope:'public-saved-jsonl-stream',operation:attempt.operation,sizes};
        observation = {...attempt,process:processInfo};
        events = [processInfo,...sizes.flatMap((bytes,index) => {
          const s = 'x'.repeat(bytes-Buffer.byteLength('{"s":""}\\n'));
          const deliveredSha256 = sha(JSON.stringify({s})+'\\n'), physicalSha256 = sha(JSON.stringify([{s}]));
          const originalRun = {namespaceId:'local',authorityScopeCid:'sha256:'+'a'.repeat(64),
            runDefinitionCid:'sha256:'+String(index).repeat(64)};
          const attemptId = 'fixture-attempt-'+index;
          const segments = bulk(bytes+1).map((block,i,all) => {
            const physicalBytes = block[1], wireBytes = physicalBytes-(i===0?1:0);
            return {physicalBytes,wireBytes,eof:i===all.length-1,inputBlocks:bulk(physicalBytes),outputBlocks:bulk(wireBytes)};
          });
          const delivery = {kind:'found',record:{state:'succeeded'},attempt:{attempt_id:attemptId},
            hostReleaseReceipt:{run_definition_cid:originalRun.runDefinitionCid,delivered_byte_count:bytes,delivered_sha256:deliveredSha256}};
          return [{phase:'seed',bytes,query:"SELECT REPEAT('x', "+s.length+") AS s"},
            {phase:'saved',bytes,originalRun},{phase:'closed',bytes,originalRun,rows:1,firstClose:true,completionMarkers:1,
              physicalBytes:bytes+1,physicalSha256,deliveredSha256,attemptId,delivery,chunkBytes,segments,
              hostImports:{input_copy:segments.length},scalarBufferExports:{fill:process.env.ACTQL_TEST_SCALAR_STREAM==='1'?1:0,read_packed:0},
              transportObserver:'cpython-local-code-monitor',transportOverflow:false}];
        })];
      } else {
        selected = [path.join(root,'packages/python-sdk/tests/test_local_journal_row_transport.py'),'--installed-diagnostic',source];
        const payload = Buffer.from(Array.from({length:256},(_,i)=>i));
        const rows = sizes.map(bytes => ({bytes,bodySha256:sha(Buffer.alloc(bytes).fill(payload)),keyBlocks:[[0,3]],
          bodyBlocks:bulk(bytes).map(block=>block.slice(0,2)),scalarCalls:[],
          imports:[['_journal_current',0],['_journal_query_header',0],['_journal_copy_row',0],['_journal_current',0]]}));
        const observed = {...identity,scope:'installed-journal-row-transport-component',sqliteClosed:true,rows};
        events = [observed];
        observation = {...base,observed};
      }
      const stdout = events.map(event=>JSON.stringify(event)).join('\\n')+'\\n', stderr = '';
      const wait = {code:0,pid:process.pid,executable,cwd:output,args:['-I','-B',...selected],stdout,stderr};
      for (const [suffix,contents] of [['.stdout',stdout],['.stderr',stderr],['.command.json',JSON.stringify(wait)]]) {
        fs.writeFileSync(path.join(output,name+suffix),contents);
      }
      fs.writeFileSync(path.join(output,'observation.json'),JSON.stringify(observation));
      process.exit(0);
    }
    const op = args[args.indexOf('--operation') + 1];
    const out = args[args.indexOf('--output') + 1];
    fs.appendFileSync(${JSON.stringify(replayLog)},JSON.stringify({args,cwd:process.cwd()}) + '\\n');
    fs.mkdirSync(out);
    fs.writeFileSync(out+'/measurements.json', '{}');
    process.exit(op === 'warm-result' ? 1 : 0);`);
  const interpreterIdentity = {python:'3.12.12',pythonExecutableSha256:sha(interpreterSource)};
  const runId = '71', attempt = '2';
  const producers = ['linux-x64','darwin-arm64'].map((key,index) => ({
    platform:key,artifactId:String(91+index),artifactDigest:'sha256:'+String(4+index).repeat(64),producerJobId:101+index,
    sourceSignatureVerified:true,sourceTreeSha:'6'.repeat(40),eventHeadSha:sourceSha,runId,attempt:2,
    artifactName:`python-wheel-acceptance-${key}-${runId}-${attempt}`,
  }));
  const pin = original('python-wheel-producers.json',{sourceSha,runId,attempt,producers});
  const moduleSha256 = 'b'.repeat(64), imageSha256 = 'c'.repeat(64);
  const manifest = {source_sha:sourceSha,platform,package_version:'0.0.3',core_abi:156,
    module_sha256:moduleSha256,image_sha256:imageSha256,wheels:ordinaryReleaseWheels(platform)};
  const cohortSha256 = original('packages/cohort/cohort.json',manifest);
  const installed = retainOrdinaryWheelInstall(original,manifest,cohortSha256,{venv,sitePackages,interpreterIdentity},
    {archiveSha256:producers.find(item => item.platform === platform)!.artifactDigest.slice(7)});
  const suite = ['first-init','cold-existing','cold-new-run','warm-select','warm-result','warm-status',
    'warm-join','warm-union','warm-decimal-sum','warm-parameters','warm-unicode'];
  const identity = {sourceSha,platform,cohortSha256};
  const clock = 'python.perf_counter_ns', times = {...identity,interpreter:executable,clock};
  function retain(options = {}, manual = true) {
    const {operations, controlFiles} = physicalSqliteControlSet(original, {...identity,moduleSha256,
      imageSha256,executable,interpreterIdentity,cancellation:installed.cancellation,...options});
    const profileSha256 = original('sqlite-profile.json',{...identity,purpose:'python-sqlite-comparison-profile',status:'passed',
      missing:[],failures:[],controlFiles,operations});
    if (!manual) return profileSha256;
    const startSha256 = original('sqlite-controls/collection-start.json',{...times,purpose:'python-sqlite-control-collection-start',startedNs:5});
    const collectionSha256 = original('sqlite-controls/collection.json',{...times,purpose:'python-sqlite-control-collection',
      startSha256,startedNs:5,completedNs:95,controlFiles});
    original('sqlite-profile-freeze.json',{...times,purpose:'python-sqlite-profile-freeze',profileSha256,collectionSha256,frozenNs:100});
    return profileSha256;
  }
  const entry = new URL('./python-release-cold-archive.mjs', import.meta.url).pathname;
  const launch = (profile: string) => spawnSync(process.execPath,[entry,'collect',root,sourceSha,pin,platform,profile],{encoding:'utf8'});
  for (const [profile,message] of [
    [() => 'f'.repeat(64), /Foreign successful SQLite profile bytes/u],
    [() => retain({journal:'delete'}), /Different physical SQLite journal/u],
    [() => retain({size:99}), /required sample set/u],
    [() => retain({eligibility:false}), /Unmatched indispensable SQLite work/u],
    [() => retain({late:true}), /escaped the original collection/u],
  ] as const) {
    const retainedProfile = retain();
    const selected = profile() ?? retainedProfile;
    const refused = launch(selected);
    assert.equal(refused.status,1,refused.stderr);
    assert.match(refused.stderr,message);
    assert.equal(existsSync(replayLog),false);
    assert.equal(existsSync(join(root,'measurements')),false);
  }
  const controlRoot = join(root,'sqlite-controls');
  rmSync(controlRoot,{recursive:true});
  rmSync(join(root,'sqlite-profile-freeze.json'));
  const command = (name: string, ...extra: string[]) => spawnSync(process.execPath,[entry,name,root,sourceSha,pin,platform,...extra],{encoding:'utf8'});
  writeFileSync(selectedClock,'5\n');
  const start = command('start-controls');
  assert.equal(start.status,0,start.stderr);
  const startFile = join(controlRoot,'collection-start.json');
  const originalStart = readFileSync(startFile);
  assert.deepEqual(JSON.parse(originalStart as unknown as string),{...times,purpose:'python-sqlite-control-collection-start',startedNs:5});
  const {start:started,startSha256} = JSON.parse(start.stdout);
  assert.deepEqual(started,JSON.parse(originalStart as unknown as string));
  assert.equal(startSha256,sha(originalStart));
  const statusOriginal = join(controlRoot,'warm-status');
  const rejectedStatus = command('status-control','4'.repeat(64));
  assert.equal(rejectedStatus.status,1,rejectedStatus.stderr);
  assert.match(rejectedStatus.stderr,/Foreign original SQLite collection start bytes/u);
  assert(!existsSync(statusOriginal + '.args.json'));
  const acceptedStatus = command('status-control',startSha256);
  assert.equal(acceptedStatus.status,0,acceptedStatus.stderr);
  const retainedStatus = readFileSync(join(statusOriginal,'canonical-status-control.json'));
  assert.deepEqual(JSON.parse(acceptedStatus.stdout),{operation:'warm-status',startSha256,
    observationSha256:sha(retainedStatus),samples:100});
  assert.deepEqual(JSON.parse(readFileSync(statusOriginal + '.args.json') as unknown as string),
    ['-I','-B',new URL('./python_sqlite_status_originals.py',import.meta.url).pathname,
      '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--venv',venv,'--source',sourceSha,
      '--cohort-sha256',cohortSha256,'--interpreter-sha256',interpreterIdentity.pythonExecutableSha256,'--output',statusOriginal]);
  for (const [mutation,reason] of [['role',/Invalid original Status statement order/u],
    ['timed',/Original Status verification read overlapped timed samples/u]] as const) {
    rmSync(statusOriginal,{recursive:true});
    writeFileSync(statusMutation,mutation);
    const refused = command('status-control',startSha256);
    assert.equal(refused.status,1,refused.stderr);
    assert.match(refused.stderr,reason);
  }
  rmSync(statusMutation);
  writeFileSync(join(statusOriginal,'canonical-status-control.json'),retainedStatus);
  const retainedPolicy = (...args: string[]) => spawnSync(process.execPath,
    [entry,'retained-policy',root,sourceSha,pin,platform,...args],{encoding:'utf8'});
  for (const operation of ['warm-status','warm-result']) {
    const output = join(controlRoot,operation,'policy.json');
    mkdirSync(dirname(output),{recursive:true});
    const badOrigin = retainedPolicy(operation,'0'.repeat(64));
    assert.equal(badOrigin.status,1,badOrigin.stderr);
    assert.match(badOrigin.stderr,/Foreign original SQLite policy collection start/u);
    assert(!existsSync(output + '.args.json'));
    const badChild = retainedPolicy(operation,startSha256);
    assert.equal(badChild.status,1,badChild.stderr);
    assert.match(badChild.stderr,/Foreign installed Python .* policy control/u);
    assert.deepEqual(JSON.parse(readFileSync(output + '.args.json') as unknown as string),
      ['-I','-B',new URL('./collect-python-result-policy.py',import.meta.url).pathname,
        '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--source',sourceSha,
        '--cohort-sha256',cohortSha256,'--operation',operation,'--output',output]);
    rmSync(output);
  }
  const diagnostic = (pin: string, operation: string) => spawnSync(process.execPath,
    [entry,'boundary',root,sourceSha,pin,platform,operation],{encoding:'utf8'});
  const publication = join(root,'diagnostic-publication-reply-loss');
  const wrongBoundaryOrigin = diagnostic('0'.repeat(64),'warm-select');
  assert.equal(wrongBoundaryOrigin.status,1);
  assert.match(wrongBoundaryOrigin.stderr,/Foreign authenticated Python wheel selection bytes/u);
  assert(!existsSync(publication));
  const recordedBoundary = diagnostic(pin,'warm-select');
  assert.equal(recordedBoundary.status,0,recordedBoundary.stderr);
  const boundaryResult = JSON.parse(recordedBoundary.stdout);
  assert.equal(boundaryResult.operation,'warm-select');
  assert.equal(boundaryResult.original.status,'passed');
  assert.equal(boundaryResult.original.files.stderr,sha(''));
  assert.deepEqual(JSON.parse(readFileSync(join(publication,'launched.json')) as unknown as string),
    ['-I','-B',new URL('./benchmark-ordinary-processes.py',import.meta.url).pathname,'--adapter','python',
      '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--venv',venv,'--source',sourceSha,
      '--operation','warm-select','--mode','diagnostic','--load','isolated','--boundary-diagnostic','--output',publication]);
  const wrongSavedBoundary = diagnostic(pin,'warm-result');
  assert.equal(wrongSavedBoundary.status,1);
  assert.match(wrongSavedBoundary.stderr,/Foreign Python Saved continuation protocol/u);
  const transport = (selectedPin: string, name: string, extra = {}) => spawnSync(process.execPath,
    [entry,'transport',root,sourceSha,selectedPin,platform,name],{encoding:'utf8',env:{...process.env,...extra}});
  const journalName = 'journal-row-transport', streamName = 'public-saved-stream';
  const journalPath = join(root,'diagnostic-'+journalName), streamPath = join(root,'diagnostic-'+streamName);
  const wrongTransport = transport('0'.repeat(64),journalName);
  assert.equal(wrongTransport.status,1);
  assert.match(wrongTransport.stderr,/Foreign authenticated Python wheel selection bytes/u);
  assert(!existsSync(journalPath));
  const journal = transport(pin,journalName);
  assert.equal(journal.status,0,journal.stderr);
  assert.equal(JSON.parse(journal.stdout).original.ordinaryRouteEligible,false);
  const stream = transport(pin,streamName);
  assert.equal(stream.status,0,stream.stderr);
  const typedStream = JSON.parse(stream.stdout).original;
  assert.equal(typedStream.transport.status,'passed');
  assert.deepEqual(typedStream.rows.map((row: {bytes: number})=>row.bytes),[1024,16384,262144]);
  rmSync(streamPath,{recursive:true});
  const scalar = transport(pin,streamName,{ACTQL_TEST_SCALAR_STREAM:'1'});
  assert.equal(scalar.status,1);
  assert.match(scalar.stderr,/original stream made scalar byte transfers/u);
  assert(existsSync(join(streamPath,streamName+'.command.json')));
  writeFileSync(startFile,Buffer.concat([originalStart,Buffer.from(' ')]));
  const wrongStart = command('freeze-controls',retain({},false),startSha256);
  assert.equal(wrongStart.status,1,wrongStart.stderr);
  assert.match(wrongStart.stderr,/Foreign original SQLite collection start bytes/u);
  assert(!existsSync(join(controlRoot,'collection.json')));
  writeFileSync(startFile,originalStart);
  assert.notEqual(command('start-controls').status,0);
  assert.deepEqual(readFileSync(startFile),originalStart);

  writeFileSync(selectedClock,'100\n');
  for (const [options,message] of [[{size:99},/required sample set/u],
    [{eligibility:false},/Unmatched indispensable SQLite work/u],[{late:true},/escaped the original collection/u]] as const) {
    const refused = command('freeze-controls',retain(options,false),startSha256);
    assert.equal(refused.status,1,refused.stderr);
    assert.match(refused.stderr,message);
    assert(!existsSync(join(root,'sqlite-profile-freeze.json')) && !existsSync(join(controlRoot,'collection.json')));
    assert.deepEqual(readFileSync(startFile),originalStart);
  }
  const approved = retain({},false);
  const cancellationPath = join(root,'packages','async-cancellation-resume.stdout');
  const cancellationBytes = readFileSync(cancellationPath);
  const replaced = {...JSON.parse(cancellationBytes as unknown as string),first_close:false};
  writeFileSync(cancellationPath,JSON.stringify(replaced));
  const invalidCancellation = command('freeze-controls',approved,startSha256);
  assert.equal(invalidCancellation.status,1);
  assert.match(invalidCancellation.stderr,/Incomplete or foreign original Python cancellation phase: async-cancellation-resume/u);
  assert(!existsSync(join(root,'sqlite-profile-freeze.json')) && !existsSync(join(controlRoot,'collection.json')));
  writeFileSync(cancellationPath,Buffer.concat([cancellationBytes,Buffer.from('\n')]));
  const changedCancellation = command('freeze-controls',approved,startSha256);
  assert.equal(changedCancellation.status,1);
  assert.match(changedCancellation.stderr,/Foreign original cancellation phase digests/u);
  writeFileSync(cancellationPath,cancellationBytes);
  const policyPath = join(controlRoot,'warm-status','policy.json');
  const policyBytes = readFileSync(policyPath);
  writeFileSync(policyPath,Buffer.concat([policyBytes,Buffer.from('\n')]));
  const changedPolicy = command('freeze-controls',approved,startSha256);
  assert.equal(changedPolicy.status,1);
  assert.match(changedPolicy.stderr,/Foreign Account policy receipt bytes: warm-status/u);
  assert(!existsSync(join(root,'sqlite-profile-freeze.json')) && !existsSync(join(controlRoot,'collection.json')));
  writeFileSync(policyPath,policyBytes);
  const created = command('freeze-controls',approved,startSha256);
  assert.equal(created.status,0,created.stderr);
  const collection = readFileSync(join(controlRoot,'collection.json'));
  const freeze = readFileSync(join(root,'sqlite-profile-freeze.json'));
  assert.equal(JSON.parse(collection as unknown as string).startSha256,sha(originalStart));
  assert.deepEqual(JSON.parse(freeze as unknown as string),{...times,purpose:'python-sqlite-profile-freeze',profileSha256:approved,
    collectionSha256:sha(collection),frozenNs:100});
  assert.deepEqual(JSON.parse(created.stdout),JSON.parse(freeze as unknown as string));
  assert.notEqual(command('freeze-controls',approved,startSha256).status,0);
  assert.deepEqual(readFileSync(join(root,'sqlite-profile-freeze.json')),freeze);
  rmSync(cancellationPath);
  const withoutCancellation = launch(approved);
  assert.equal(withoutCancellation.status,1);
  assert.match(withoutCancellation.stderr,/async-cancellation-resume[.]stdout/u);
  assert(!existsSync(replayLog) && !existsSync(join(root,'measurements')));
  writeFileSync(cancellationPath,cancellationBytes);
  rmSync(policyPath);
  const missingPolicy = launch(approved);
  assert.equal(missingPolicy.status,1);
  assert.match(missingPolicy.stderr,/warm-status.*policy.json/u);
  assert(!existsSync(replayLog) && !existsSync(join(root,'measurements')));
  writeFileSync(policyPath,policyBytes);
  const result = launch(approved);
  assert.equal(result.status,1,result.stderr);
  assert.deepEqual(JSON.parse(result.stdout),{operations:suite,firstFailed:'warm-result'});
  const logs = readFileSync(replayLog,'utf8').trim().split('\n').map(line => JSON.parse(line));
  assert.equal(logs.length,suite.length);
  for (const [index,operation] of suite.entries()) {
    const {args,cwd} = logs[index];
    assert.equal(cwd,root);
    assert.deepEqual(args, ['-I','-B',new URL('./benchmark-ordinary-processes.py',import.meta.url).pathname,
      '--adapter','python','--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,
      '--venv',venv,'--source',sourceSha,'--operation',operation,'--mode','final','--load','isolated',
      '--output',join(root,'measurements',operation),'--after-sqlite-freeze-ns','100']);
    assert(existsSync(join(root,'measurements',operation,'measurements.json')));
  }
  assert.equal(readFileSync(join(root,'first-failed-operation.txt'),'utf8'),'warm-result\n');
  assert.equal(existsSync(join(root,'active-operation.txt')),false);
  const duplicate = launch(approved);
  assert.equal(duplicate.status,1);
  assert.match(duplicate.stderr,/EEXIST/u);
  assert.equal(readFileSync(replayLog,'utf8').trim().split('\n').length,suite.length);
});
