import {createHash} from 'node:crypto';
import {isAbsolute, join} from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import {assessBoundaries} from './operation-performance-boundaries.mjs';
import {verifyPythonPublicationReplyLoss, verifyPythonSavedContinuation, verifyPythonReopenBoundary}
  from './operation-performance-python-boundaries.mjs';
import {verifyPythonBoundaryOriginals} from './operation-performance-python-diagnostic-originals.mjs';
import {pythonBoundaryDiagnostics, pythonDiagnosticSections, pythonOperationCase}
  from './operation-performance-python-input.mjs';
import {assessPythonRetainedDelivery} from './operation-performance-python-population.mjs';
import {assessPythonProcessEvidence} from './operation-performance-python-process.mjs';
import {assessPythonOriginalReceipts} from './operation-performance-python-samples.mjs';
import type {admittedPythonSavedRunHistory} from './operation-performance-python-saved-history.mjs';
import {matchesPythonWheelRuntime} from './operation-performance-python-stream.mjs';
import {evidenceHash, integer, nonempty, outcome, requireValue} from './operation-performance-sample-summary.mjs';
import {assessChunks, assessHistory, assessHistoryOperations, assessStructure} from './operation-performance-work.mjs';

type Stage = Parameters<typeof verifyPythonBoundaryOriginals>[0];
type Binding = Partial<Record<'sourceSha' | 'cohortSha256' | 'environmentSha256' | 'historyProtocolSha256', unknown>>;
type Route = Binding & {executionPath?: unknown; environment?: unknown; protocol?: unknown};
type DeliveryInventory = Parameters<typeof assessPythonRetainedDelivery>[0];
type BoundaryRow = Parameters<typeof assessBoundaries>[0][number] & {deliveries?: {before?: DeliveryInventory; after?: DeliveryInventory}};
type ProcessObservation = Parameters<typeof verifyPythonBoundaryOriginals>[2] & {module?: unknown; image?: unknown};
type Report = Route & {
  structure?: Binding & Parameters<typeof assessStructure>[0];
  history?: Binding & {rows?: Parameters<typeof assessHistory>[0]};
  chunks?: Binding & {rows?: Parameters<typeof assessChunks>[0]};
  boundaries?: Binding & {protocol?: unknown; observed?: ProcessObservation; rows?: readonly BoundaryRow[]};
};
type Section = typeof pythonDiagnosticSections[number];
type SelectedSection = {[Name in Section]: [Name, Report[Name]]}[Section];
type Assessment = {failures: readonly string[]; missing: readonly string[]};
type RetainedBoundary = NonNullable<Parameters<typeof verifyPythonBoundaryOriginals>[3]>;
type ReopenOriginals = {measurements?: Buffer; children?: Parameters<typeof assessPythonOriginalReceipts>[2]};
type RetainedDiagnostics = Record<string, RetainedBoundary | undefined> & {reopen?: ReopenOriginals};
type ProcessReport = Parameters<typeof assessPythonProcessEvidence>[2];
type Child = NonNullable<ProcessReport['observations']>[number];
type ReopenChild = Child & {command?: {cwd?: unknown; startedNs?: unknown; endedNs?: unknown}};
type ReopenSeries = Route & {operation?: unknown; mode?: unknown; load?: unknown; profiled?: unknown; fixtureSha256?: unknown;
  samples: readonly (Parameters<typeof assessPythonProcessEvidence>[3]['samples'][number] & Binding)[]};
type ReopenReport = Route & Parameters<typeof assessPythonOriginalReceipts>[1] & {
  reopen?: {moduleSha256?: unknown; imageSha256?: unknown; boundary?: unknown};
  latency?: ReopenSeries[]; seed?: ReopenChild; observations?: ReopenChild[];
  installedPayloadsUnchanged?: unknown; cleanup?: {closed?: unknown; failure?: unknown};
  firstFailure?: unknown; packageFailure?: unknown;
};
const bindingFields = ['sourceSha', 'cohortSha256', 'environmentSha256'] as const;
const seriesFields = ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const;

export function assessPythonDiagnostics(stage: Stage, reports: ReadonlyMap<string, Report>,
  savedHistory: ReturnType<typeof admittedPythonSavedRunHistory>, originals: RetainedDiagnostics | undefined,
  operations: readonly string[]) {
  const history: Parameters<typeof assessHistory>[0][number][] = [];
  const boundaries: BoundaryRow[] = [];
  const structure: Record<string, ReturnType<typeof assessStructure>> = {};
  const chunks: Record<string, ReturnType<typeof assessChunks>> = {};
  const diagnosticProcesses: Record<string, ReturnType<typeof verifyPythonBoundaryOriginals>> = {};
  let reopenDiagnostic: ReturnType<typeof verifyPythonReopenOriginals> | undefined;
  for (const [operation, report] of reports) {
    const sections = pythonDiagnosticSections.map(name => [name, report[name]]) as SelectedSection[];
    for (const [name, section] of sections) {
      if (section === undefined) continue;
      requireValue(section && bindingFields
        .every(key => section[key] === report[key]), `Foreign Python ${operation} ${name} evidence`);
      if (name === 'boundaries' && section.protocol !== undefined) {
        requireValue(Object.hasOwn(pythonBoundaryDiagnostics, operation), 'Unknown Python boundary diagnostic route');
        requireValue(section.observed && matchesPythonWheelRuntime(stage.python.runtime, section.observed.module, section.observed.image),
          `Foreign Python ${operation} boundary module or AOT image`);
        const rows = operation === 'warm-select' ? [verifyPythonPublicationReplyLoss(section)]
          : verifyPythonSavedContinuation(section, operation);
        const original = verifyPythonBoundaryOriginals(stage, operation as keyof typeof pythonBoundaryDiagnostics,
          section.observed, originals?.[operation]);
        diagnosticProcesses[operation] = original;
        if (original.status === 'passed') boundaries.push(...rows);
        continue;
      }
      requireValue(section.historyProtocolSha256 === report.historyProtocolSha256,
        `Foreign Python ${operation} ${name} evidence`);
      if (name === 'structure') {
        requireValue(Array.isArray(section.operations) && section.operations.every(row => row?.operation === operation),
          `Foreign Python ${operation} structure route`);
        structure[operation] = assessStructure(section, operation === 'cold-new-run');
        continue;
      }
      requireValue(Array.isArray(section.rows), `Python ${operation} ${name} rows required`);
      switch (name) {
        case 'history':
          requireValue(section.rows.every(row => row?.operation === operation), `Foreign Python ${operation} history route`);
          for (const row of section.rows) history.push(row);
          break;
        case 'chunks':
          // The sizes in a streaming series share one operation and protocol.
          chunks[operation] = assessChunks(section.rows);
          break;
        case 'boundaries':
          for (const row of section.rows) {
            if (row.case === 'reopen-cache-miss') {
              requireValue(reopenDiagnostic === undefined, 'Duplicate Python reopen diagnostic');
              verifyPythonReopenBoundary(row, operation);
              reopenDiagnostic = verifyPythonReopenOriginals(stage, row, report, originals?.reopen);
              if (reopenDiagnostic.status !== 'passed') continue;
            }
            requireValue(!['cancel-or-budget', 'chunk-interrupted', 'configuration-missing', 'used-row-tamper'].includes(row.case),
              'Python Saved boundary requires its observed continuation protocol');
            requireValue(row.case !== 'commit-unknown',
              'Python publication reply loss requires its observed original COMMIT protocol');
            boundaries.push(row);
          }
          break;
      }
    }
  }

  function summarizeRoutes<Result extends Assessment>(routes: Record<string, Result>, required: readonly string[]) {
    const failures = [], missing = [...required];
    for (const [operation, result] of Object.entries(routes)) {
      failures.push(...result.failures.map(reason => `${operation}: ${reason}`));
      missing.push(...result.missing.map(reason => `${operation}: ${reason}`));
    }
    return outcome(failures, missing, {operations: routes});
  }

  const generalHistory = assessHistory(history);
  let histories: typeof generalHistory & {savedRunHistory?: unknown} = generalHistory;
  if (savedHistory.receipt) {
    // This existing fixture uses sys.setprofile during Result read. The
    // installed SDK excludes closed reconciliation under that profiler.
    // Keep the original counters and their checks as diagnostic evidence.
    const savedRunHistory = {
      ...savedHistory.receipt,
      ordinaryRouteEligible: false,
      ...(savedHistory.rows.length ? {profiledPhysicalReads: assessHistoryOperations(savedHistory.rows, ['warm-result'])} : {}),
      ...('settingsChecks' in savedHistory && savedHistory.settingsChecks?.length
        ? {profiledSettingsInventory: assessStructure({operations: savedHistory.settingsChecks})} : {}),
    };
    const missing = [...generalHistory.missing, ...('missing' in savedHistory.receipt ? savedHistory.receipt.missing : [])];
    histories = {...generalHistory, ...outcome(generalHistory.failures, missing), savedRunHistory};
  }
  const structural = summarizeRoutes(structure, operations.filter(name => !Object.hasOwn(structure, name)));
  const boundaryGate = assessBoundaries(boundaries);
  const receipts = [...Object.values(diagnosticProcesses), ...(reopenDiagnostic ? [reopenDiagnostic] : [])];
  const boundaryMissing = receipts.flatMap(process => process.missing);
  const boundaryFailures = receipts.flatMap(process => process.failures);
  return {
    structure: structural,
    history: histories,
    chunks: summarizeRoutes(chunks, Object.keys(chunks).length ? [] : ['original Python streaming series']),
    boundaries: outcome([...boundaryGate.failures, ...boundaryFailures], [...boundaryGate.missing, ...boundaryMissing],
      {diagnosticProcesses, ...(reopenDiagnostic ? {reopenDiagnostic} : {})}),
  };
}

function verifyPythonReopenOriginals(stage: Stage, boundary: BoundaryRow, measured: Route, retained: ReopenOriginals | undefined) {
  if (!retained?.measurements) return outcome([], ['original cold Saved reopen diagnostic report']);
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const report = JSON.parse(decoder.decode(retained.measurements)) as ReopenReport;
  requireValue(report && ([...bindingFields, 'historyProtocolSha256', 'executionPath'] as const)
    .every(key => report[key] === measured[key]) && isDeepStrictEqual(report.environment, measured.environment) &&
    isDeepStrictEqual(report.protocol, measured.protocol) &&
    report.reopen && matchesPythonWheelRuntime(stage.python.runtime, report.reopen.moduleSha256, report.reopen.imageSha256),
  'Foreign cold Saved reopen cohort, protocol or runtime');
  requireValue(isDeepStrictEqual(report.reopen.boundary, boundary), 'Cold Saved boundary differs from the original diagnostic report');
  const series = report.latency?.[0], sample = series?.samples?.[0], seed = report.seed, child = report.observations?.[0];
  const cwd = seed?.command?.cwd;
  requireValue(report.latency?.length === 1 && series && series.operation === 'cold-existing' && series.mode === 'diagnostic' &&
    series.load === 'isolated' && series.samples?.length === 1 && report.observations?.length === 1 &&
    sample && seed && child && seed.pid === boundary.seedPid && child.pid === boundary.reopenedPid &&
    isDeepStrictEqual(seed.originalRun, boundary.originalRun) && isDeepStrictEqual(child.originalRun, boundary.reopenedRun) &&
    seed.command && child.command && cwd === child.command.cwd && typeof cwd === 'string' && isAbsolute(cwd) &&
    integer(seed.command.endedNs) && integer(child.command.startedNs) && seed.command.endedNs <= child.command.startedNs &&
    cwd.endsWith('/diagnostic-reopen') && sample.stateId === join(cwd, 'existing-state') &&
    Array.isArray(seed.command.args) && seed.command.args[4] === join(cwd, 'seed-config.json') &&
    Array.isArray(child.command.args) && child.command.args[4] === join(cwd, '0-config.json'),
  'Cold Saved boundary differs from the original seed and reopened child');
  const expected = evidenceHash(pythonOperationCase('cold-existing').expected);
  requireValue(report.installedPayloadsUnchanged === true && report.cleanup?.closed === true && !report.firstFailure &&
    !report.packageFailure && !report.cleanup.failure && sample.completed === true && sample.verified === true &&
    sample.actualSha256 === expected && series.profiled === false &&
    series.fixtureSha256 === evidenceHash(pythonOperationCase('cold-existing')) &&
    seriesFields.every(key =>
      report[key] === series[key] && report[key] === sample[key]),
  'Missing the ordinary cold Saved result, first close or exact diagnostic route');
  const processes = assessPythonProcessEvidence(stage, 'cold-existing', report, series);
  const originals = assessPythonOriginalReceipts('cold-existing', report, retained.children);
  const before = boundary.deliveries?.before, after = boundary.deliveries?.after;
  const first = assessPythonRetainedDelivery(before, 1), second = assessPythonRetainedDelivery(after, 2);
  const failures = [...processes.failures, ...originals.failures, ...first.failures, ...second.failures];
  const missing = [...processes.missing, ...originals.missing, ...first.missing, ...second.missing];
  if (first.status === 'passed' && second.status === 'passed' &&
      (!isDeepStrictEqual(before?.carrier, after?.carrier) ||
        !after?.attempts?.some(attempt => isDeepStrictEqual(attempt, before?.attempts?.[0])))) {
    failures.push('Cold Saved changed the seed carrier or original delivery');
  }
  return outcome(failures, missing, {
    reportSha256: createHash('sha256').update(retained.measurements).digest('hex'),
    children: originals.receipts,
    ...(first.status === 'passed' && second.status === 'passed' ? {deliverySha256: evidenceHash(boundary.deliveries)} : {}),
  });
}
