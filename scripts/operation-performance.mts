import {createHash} from 'node:crypto';
import {dirname, resolve} from 'node:path';
import {addNativeSqliteDiagnostic, parsePerformanceCommand, readPerformanceReport, readPythonOrdinaryBinding,
  writePerformanceAssessment} from './operation-performance-command.mjs';
import {assessBoundaries} from './operation-performance-boundaries.mjs';
import {assessChunks, assessFunctions, assessHistory, assessStructure} from './operation-performance-work.mjs';
export {assessBoundaries, boundaryExpectations} from './operation-performance-boundaries.mjs';
export {assessChunks, assessFunctions, assessHistory, assessStructure, historySizes} from './operation-performance-work.mjs';
export {assessPythonReleaseMeasurements, assessPythonSqliteControls, freezePythonSqliteProfile}
  from './operation-performance-python-release.mjs';
import {publicLatencyTarget, integer, requireValue, digest, evidenceHash, outcome} from './operation-performance-sample-summary.mjs';
export {publicLatencyTarget, latencySummary, resourceSummary, assessPublicLatencySamples} from
  './operation-performance-sample-summary.mjs';
import {assessLatency, assessLatencyTarget, assessPythonOrdinaryLatency, operationTargets} from './operation-performance-latency.mjs';
import {calibrateSqliteComparisonProfile} from './operation-performance-sqlite-comparison.mjs';
import {assessNativeSqliteDiagnostic} from './operation-performance-native-sqlite.mjs';
import {assessPriorityTransition} from './operation-performance-priority.mjs';
export {assessPriorityTransition} from './operation-performance-priority.mjs';
export {priorityTransitionTarget} from './operation-performance-sample-summary.mjs';
export {assessLatency, assessPythonOrdinaryLatency, calibratedLatencyTarget, collectOperationSamples, operationTargets,
  recordOperationMeasurements} from './operation-performance-latency.mjs';
export {calibrateSqliteComparisonProfile} from './operation-performance-sqlite-comparison.mjs';
export {sqliteComparisonPolicy} from './operation-performance-sample-summary.mjs';
export {assessNativeSqliteDiagnostic} from './operation-performance-native-sqlite.mjs';
type EvidenceIdentity = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type RowEvidence<Rows> = EvidenceIdentity & {rows: Rows};
type Sections = {
  functional: RowEvidence<Parameters<typeof assessFunctions>[0]>;
  structure: EvidenceIdentity & Parameters<typeof assessStructure>[0];
  history: RowEvidence<Parameters<typeof assessHistory>[0]>;
  chunks: RowEvidence<Parameters<typeof assessChunks>[0]>;
  boundaries: RowEvidence<Parameters<typeof assessBoundaries>[0]>;
};
type Gate = ReturnType<typeof outcome>;
type PerformanceReport = EvidenceIdentity & Partial<Sections> & {
  sourceSha: string;
  comparison?: Parameters<typeof assessLatency>[1] & {nativeSqliteDiagnostic?: {control: unknown; protocolText: unknown}};
  latency?: readonly (Parameters<typeof assessLatency>[0] & EvidenceIdentity)[];
};

const sectionAssessors: {[Name in keyof Sections]: (section: Sections[Name]) => Gate} = {
  functional: section => assessFunctions(section.rows),
  structure: section => {
    const gate = assessStructure(section);
    const omitted = Object.keys(operationTargets).filter(operation => !section.operations?.some(row => row.operation === operation));
    return {...gate, missing: [...gate.missing, ...omitted.map(operation => `${operation}: public-operation work coverage`)],
      status: gate.status === 'passed' && omitted.length ? 'incomplete' : gate.status};
  },
  history: section => assessHistory(section.rows),
  chunks: section => assessChunks(section.rows),
  boundaries: section => assessBoundaries(section.rows),
};

function assessSection<Name extends keyof Sections>(name: Name, section: Sections[Name]) {
  return sectionAssessors[name](section);
}

// Acceptance evidence only. This module grants no runtime authority and does
// not replace package provenance, the public result oracle, or resource guards.
export function assessPerformanceEvidence(report: unknown) {
  return assessBoundPerformanceEvidence(report);
}

function assessBoundPerformanceEvidence(input: unknown,
    pythonBinding?: Awaited<ReturnType<typeof readPythonOrdinaryBinding>>) {
  const report = input as PerformanceReport;
  requireValue(/^[a-f0-9]{40}$/u.test(report.sourceSha ?? '') && digest(report.cohortSha256), 'Fixed ordinary cohort identity required');
  requireValue(digest(report.environmentSha256) && digest(report.historyProtocolSha256), 'Environment and history protocol identities required');
  const native = report.comparison?.nativeSqliteDiagnostic;
  let diagnostics;
  if (native !== undefined) {
    requireValue(native && Object.keys(native).sort().join(',') === 'control,protocolText',
      'Explicit Native control and protocol text required');
    diagnostics = {nativeSqlite: assessNativeSqliteDiagnostic(native.control, native.protocolText)};
  }
  const gates: Record<string, Gate> = {}, failures: string[] = [], missing: string[] = [], seen = new Set<string>();
  for (const series of report.latency ?? []) {
    requireValue(series.cohortSha256 === report.cohortSha256, 'Latency cohort differs from functional/structural cohort');
    requireValue(series.environmentSha256 === report.environmentSha256 &&
      series.historyProtocolSha256 === report.historyProtocolSha256, 'Latency environment or history protocol differs');
    requireValue(!seen.has(series.operation), 'Duplicate operation series');
    seen.add(series.operation);
    gates[series.operation] = pythonBinding
      ? assessPythonOrdinaryLatency(series, report.comparison) : assessLatency(series, report.comparison);
  }
  for (const operation of Object.keys(operationTargets)) if (!seen.has(operation)) missing.push(operation);
  for (const name of Object.keys(sectionAssessors) as Array<keyof Sections>) {
    const section = report[name];
    if (!section) { missing.push(name); continue; }
    requireValue(section.cohortSha256 === report.cohortSha256, `${name} cohort differs from latency cohort`);
    requireValue(section.environmentSha256 === report.environmentSha256 &&
      section.historyProtocolSha256 === report.historyProtocolSha256, `${name} environment or history protocol differs`);
    gates[name] = assessSection(name, section);
  }
  for (const [name, gate] of Object.entries(gates)) {
    failures.push(...gate.failures.map(reason => `${name}: ${reason}`));
    missing.push(...gate.missing.map(reason => `${name}: ${reason}`));
  }
  return outcome(failures, missing, {sourceSha: report.sourceSha, cohortSha256: report.cohortSha256, gates,
    ...(diagnostics ? {diagnostics} : {}),
    ...(pythonBinding ? {pythonLatency: pythonBinding} : {}),
    qualification: 'Assesses supplied measurements; does not authenticate their provenance or establish full product completion.'});
}

type SamplingRoute = Parameters<typeof assessLatencyTarget>[0];
type Identities = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type QueryFixture = {text: string; expected: unknown};
type NativeCommand = {args: readonly string[]; cwd: string; pid: number; code: number; wallNs: number; stdout: string};
type NativeResponse = {
  run: {run_id: string; status: string}; delivery_status: string;
  deliveries: readonly {status: string; run_id: string;
    request: {path: string; format: string; result: string; result_cid: string}}[];
};
type NativeSample = SamplingRoute['samples'][number] & Identities & {
  childWallNs: number; command: NativeCommand; publicResponse?: NativeResponse;
  publicOperationId: string; publicRunId: string; runRefSha256: string; resultRefSha256: string;
  queryPath: string; queryFileSha256: string; querySha256: string; outputPath: string;
  expectedSha256: string; actualSha256: string;
};
type NativeSeries = Omit<SamplingRoute, 'samples'> & Identities & {
  publicWorkload: {kind: string; fixtures?: unknown; originals?: unknown}; samples: readonly NativeSample[];
};
type NativeReport = Identities & {
  selection: string; executionPath: string; sourceSha: string; mode: string; environment: unknown;
  historyProtocol: {selection: string; mode: string; samplesPerOperation: number; firstQuery: QueryFixture;
    queries: readonly QueryFixture[]};
  firstFailure?: unknown; packageFailure?: unknown; installedPayloadsUnchanged?: boolean;
  cleanup?: {closed?: boolean}; initialization?: {code: number; pid: number; wallNs: number};
  firstQuery?: NativeSample; latency?: readonly NativeSeries[];
  publicCallAttempts?: {init: number; run: number; result: number};
  functional: Identities & {rows?: readonly {operation: string; completed?: boolean;
    fixtureSha256?: string; expectedSha256?: string; actualSha256?: string}[]};
};

// CLI startup is measured on both routes. These targets do not add Native
// requirements to the retained-Host SDK gate or establish full acceptance.
export const nativeOperationTarget = Object.freeze({samples: 100, medianMs: 100,
  publicEndToEnd: true, ...publicLatencyTarget});
export function assessNativeOperations(reportInput: unknown) {
  const report = reportInput as NativeReport | null | undefined;
  requireValue(report?.selection === 'native-operations' && report.executionPath === 'native-cli' &&
    /^[a-f0-9]{40}$/u.test(report.sourceSha), 'Ordinary Native operation report required');
  const identities = ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const;
  requireValue(identities.every(key => digest(report[key])), 'Exact Native cohort/environment/protocol required');
  const failures: string[] = [], missing: string[] = [], checks: Record<string, ReturnType<typeof assessLatencyTarget>> = {};
  requireValue(evidenceHash(report.environment) === report.environmentSha256, 'Native environment differs from its identity');
  const protocol = report.historyProtocol, count = report.mode === 'final' ? 100 : 3;
  requireValue(['diagnostic', 'final'].includes(report.mode) && protocol?.selection === 'native-operations' &&
    protocol.mode === report.mode && protocol.samplesPerOperation === count &&
    evidenceHash(protocol) === report.historyProtocolSha256, 'Native protocol differs from its original identity');
  requireValue(protocol.firstQuery?.text === 'SELECT 0 AS id' &&
    evidenceHash(protocol.firstQuery.expected) === evidenceHash([{id: 0}]), 'Separate Native first query/oracle required');
  requireValue(protocol.queries?.length === count && protocol.queries.every((row, index) =>
    row.text === `SELECT ${index + 1} AS id` && evidenceHash(row.expected) === evidenceHash([{id: index + 1}])),
  'Varied Native query/oracle protocol required');
  if (report.firstFailure != null || report.packageFailure != null) failures.push('known original public/package failure');
  if (report.installedPayloadsUnchanged !== true) missing.push('successful final installed-package correspondence');
  if (report.cleanup?.closed === false) failures.push('original process cleanup failed');
  else if (report.cleanup?.closed !== true) missing.push('actual original process completion');
  if (report.initialization?.code !== 0 || !integer(report.initialization.pid) || report.initialization.pid <= 0 ||
    !integer(report.initialization.wallNs) || report.initialization.wallNs <= 0) {
    missing.push('separate successful ordinary initialization with actual child');
  }
  const returnedRun = (row: NativeSample, fixture: QueryFixture, name: string) => {
    requireValue(typeof row.stateId === 'string' && row.stateId &&
      row.queryPath === `${row.stateId}/${name}.aql` && row.outputPath === `${row.stateId}/${name}.jsonl` &&
      row.queryFileSha256 === createHash('sha256').update(fixture.text + ';\n').digest('hex') &&
      row.querySha256 === evidenceHash(fixture.text) && row.expectedSha256 === evidenceHash(fixture.expected) &&
      row.actualSha256 === row.expectedSha256, 'Actual Native query/output identity differs');
    requireValue(row.command?.cwd === row.stateId && evidenceHash(row.command.args) === evidenceHash(
      ['run', `${name}.aql`, '--output', `${name}.jsonl`, '--json']), 'Actual Native NEW command differs');
    const response = row.publicResponse, delivery = response?.deliveries?.[0]!, request = delivery?.request;
    requireValue(typeof row.command.stdout === 'string' && evidenceHash(JSON.parse(row.command.stdout)) === evidenceHash(response),
      'Native returned response differs from actual command output');
    requireValue(typeof row.publicRunId === 'string' && row.publicRunId && response?.run?.run_id === row.publicRunId &&
      response.run.status === 'succeeded' && response.delivery_status === 'delivered' && response.deliveries.length === 1 &&
      delivery.status === 'delivered' && delivery.run_id === row.publicRunId && request?.path === row.outputPath &&
      request.format === 'jsonl' && typeof request.result === 'string' && request.result &&
      typeof request.result_cid === 'string' && request.result_cid, 'Original Native Run/Result delivery correspondence required');
    requireValue(row.runRefSha256 === evidenceHash({runId: row.publicRunId}) &&
      row.resultRefSha256 === evidenceHash({runId: row.publicRunId, resultName: request.result, resultCid: request.result_cid}),
    'Native returned reference differs');
    return request.result;
  };
  const first = report.firstQuery;
  if (first?.verified === false) failures.push('separate first query failed');
  else if (first?.completed !== true || first.verified !== true ||
    first.expectedSha256 !== evidenceHash([{id: 0}]) || first.actualSha256 !== first.expectedSha256) {
    missing.push('separate first query and materialized-row oracle');
  }
  if (first?.verified === true) {
    requireValue(integer(first.pid) && first.pid > 0 && first.command?.pid === first.pid && first.command.code === 0 &&
      integer(first.childWallNs) && first.childWallNs > 0 && first.command.wallNs === first.childWallNs &&
      integer(first.wallNs) && first.wallNs >= first.childWallNs &&
      first.querySha256 === evidenceHash(protocol.firstQuery.text), 'Actual separate first Native child/query required');
    returnedRun(first, protocol.firstQuery, 'first');
  }
  const series = new Map<string, NativeSeries>();
  for (const value of report.latency ?? []) {
    requireValue(['cold-new-run', 'cold-result'].includes(value.operation) && !series.has(value.operation), 'Unknown or duplicate Native route');
    requireValue(identities.every(key => value[key] === report[key]) && value.mode === report.mode,
      'Native route mixes original cohort/environment/protocol');
    requireValue(value.fixtureSha256 === evidenceHash(value.publicWorkload), 'Native workload identity differs');
    requireValue(value.samples.every(row => identities.every(key => row[key] === report[key])), 'Mixed Native sample identities');
    const assessed = assessLatencyTarget(value, nativeOperationTarget);
    checks[value.operation] = assessed;
    failures.push(...assessed.failures.map(reason => `${value.operation}: ${reason}`));
    missing.push(...assessed.missing.map(reason => `${value.operation}: ${reason}`));
    series.set(value.operation, value);
  }
  const fresh = series.get('cold-new-run'), saved = series.get('cold-result');
  for (const name of ['cold-new-run', 'cold-result']) if (!series.has(name)) missing.push(`${name}: actual raw population`);
  const rows = [first, ...[...series.values()].flatMap(value => value.samples)].filter(Boolean) as NativeSample[];
  const pids = [report.initialization?.pid, ...rows.map(row => row.pid)].filter(value => value !== undefined);
  if (new Set(pids).size !== pids.length) failures.push('Native operations must use distinct actual child processes');
  if (rows.some(row => row.stateId !== first?.stateId) || typeof first?.stateId !== 'string' || !first.stateId) {
    failures.push('Native routes must retain the same actual project state');
  }
  const attempts = report.publicCallAttempts;
  if (!attempts) missing.push('actual public command attempts');
  else if (attempts.init !== 1 || attempts.run !== (first ? 1 : 0) + (fresh?.samples.length ?? 0) ||
    attempts.result !== (saved?.samples.length ?? 0)) failures.push('Native command attempts differ from observed public operations');
  const operationIds = rows.map(row => row.publicOperationId);
  if (operationIds.some(value => typeof value !== 'string' || !value) || new Set(operationIds).size !== operationIds.length) {
    failures.push('Native public-operation identity reused or missing');
  }
  const originals: Array<NativeSample & {resultName: string}> = [];
  const runIds = new Set(first?.publicRunId ? [first.publicRunId] : []);
  if (fresh) {
    requireValue(fresh.publicWorkload.kind === 'new-durable-run-result-file-rows' &&
      evidenceHash(fresh.publicWorkload.fixtures) === evidenceHash(protocol.queries.map(row => ({
        querySha256: evidenceHash(row.text), expectedSha256: evidenceHash(row.expected)}))), 'Native query population differs');
    for (const [index, row] of fresh.samples.entries()) {
      if (row.verified !== true) continue;
      const expected = protocol.queries[index];
      requireValue(expected, 'Native query population exceeded');
      const resultName = returnedRun(row, expected, `new-${index}`);
      requireValue(!runIds.has(row.publicRunId), 'Native new Run identity reused');
      runIds.add(row.publicRunId);
      if (originals.length < 3) originals.push({...row, resultName});
    }
  }
  if (saved) {
    requireValue(saved.publicWorkload.kind === 'saved-original-result-rows' && originals.length > 0 &&
      evidenceHash(saved.publicWorkload.originals) === evidenceHash(originals.map(row => Object.fromEntries(
        (['runRefSha256', 'resultRefSha256', 'expectedSha256'] as const).map(key => [key, row[key]])))), 'Saved Native original population differs');
    for (const [index, row] of saved.samples.entries()) {
      if (row.verified !== true) continue;
      const original = originals[index % originals.length]!;
      requireValue((['runRefSha256', 'resultRefSha256', 'expectedSha256', 'publicRunId'] as const).every(key => row[key] === original[key]) &&
        row.actualSha256 === row.expectedSha256 && row.command?.cwd === row.stateId && evidenceHash(row.command.args) === evidenceHash(
          ['result', original.publicRunId, '--result', original.resultName, '--format', 'jsonl']), 'Saved Native target or rows differ');
    }
  }
  requireValue(identities.every(key => report.functional?.[key] === report[key]), 'Native functional evidence differs');
  for (const [name, value] of series) {
    const matches = report.functional.rows?.filter(row => row.operation === name) ?? [];
    requireValue(matches.length === 1, 'Native functional population binding required');
    const row = matches[0]!;
    if (row.completed !== true) missing.push(`${name}: complete functional population`);
    else requireValue(row.fixtureSha256 === value.fixtureSha256 &&
      row.expectedSha256 === evidenceHash(value.samples.map(row => row.expectedSha256)) &&
      row.actualSha256 === evidenceHash(value.samples.map(row => row.actualSha256)), 'Native functional oracle differs');
    for (const sample of value.samples) {
      if (sample.verified !== true) continue;
      requireValue(sample.command?.pid === sample.pid && sample.command.code === 0 &&
        integer(sample.childWallNs) && sample.childWallNs > 0 && sample.command.wallNs === sample.childWallNs && sample.wallNs >= sample.childWallNs,
      'Actual Native child completion/boundary required');
    }
  }
  return outcome(failures, missing, {purpose: 'native-cli-latency-functional-only', sourceSha: report.sourceSha,
    cohortSha256: report.cohortSha256, target: nativeOperationTarget, checks, fullPerformanceAccepted: false,
    releaseAccepted: false, unverified: ['matched SQLite public-operation comparator', 'same-candidate permission/Unknown/recovery safety',
      'bounded history/temporary resource and structural evidence'],
    qualification: 'A passing selected latency/functional gate is not full public performance, safety, SQLite equivalence or release acceptance.'});
}

async function main(args: readonly string[]) {
  const {path, options, calibration, priority, native, python, freezePython} = parsePerformanceCommand(args, true);
  const input = await readPerformanceReport(path);
  if (python || freezePython) {
    const {runPythonReleaseAssessment} = await import('./operation-performance-python-release.mjs');
    const result = await runPythonReleaseAssessment(input, options, freezePython);
    await writePerformanceAssessment(result, options['--output']);
    return freezePython || result.status === 'passed' ? 0 : 1;
  }
  if (priority) {
    const {verifyOrdinaryPriorityEvidence} = await import('./ordinary-priority-evidence.mjs');
    const verified = await verifyOrdinaryPriorityEvidence(dirname(resolve(path)), input, process.env);
    const result = assessPriorityTransition(input as Parameters<typeof assessPriorityTransition>[0], verified);
    await writePerformanceAssessment(result, options['--output']);
    return result.status === 'passed' ? 0 : 1;
  }
  const pythonBinding = await readPythonOrdinaryBinding(input, options);
  await addNativeSqliteDiagnostic(input, options['--native-sqlite-control'], options['--native-sqlite-protocol']);
  const resultControl = options['--result-control'] ? await readPerformanceReport(options['--result-control']) : undefined;
  const result = calibration ? {baseline: input, ...(resultControl ? {resultControl} : {}),
    profile: calibrateSqliteComparisonProfile(
      input as Parameters<typeof calibrateSqliteComparisonProfile>[0],
      resultControl as Parameters<typeof calibrateSqliteComparisonProfile>[1])}
    : native ? assessNativeOperations(input) : assessBoundPerformanceEvidence(input, pythonBinding);
  await writePerformanceAssessment(result, options['--output']);
  return calibration || ('status' in result && result.status === 'passed') ? 0 : 1;
}
const {pathToFileURL} = await import('node:url');
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { process.exitCode = await main(process.argv.slice(2)); }
  catch (error) { console.error(String((error as Error).message)); process.exitCode = 2; }
}
