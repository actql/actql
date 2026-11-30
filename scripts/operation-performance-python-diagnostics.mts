import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import {assessBoundaries} from './operation-performance.mjs';
import {verifyPythonPublicationReplyLoss, verifyPythonSavedContinuation}
  from './operation-performance-python-boundaries.mjs';
import {verifyPythonBoundaryOriginals} from './operation-performance-python-diagnostic-originals.mjs';
import {pythonBoundaryDiagnostics, pythonDiagnosticSections}
  from './operation-performance-python-input.mjs';
import {assessPythonSavedReopenEvidence} from './operation-performance-python-seeded-cold.mjs';
import type {assessPythonOriginalReceipts} from './operation-performance-python-samples.mjs';
import type {admittedPythonSavedRunHistory} from './operation-performance-python-saved-history.mjs';
import {matchesPythonWheelRuntime} from './operation-performance-python-stream.mjs';
import {outcome, requireValue} from './operation-performance-sample-summary.mjs';
import {assessChunks, assessHistory, assessHistoryOperations, assessStructure} from './operation-performance.mjs';

type Stage = Parameters<typeof verifyPythonBoundaryOriginals>[0] & {python: {consumer?: unknown}};
type Binding = Partial<Record<'sourceSha' | 'cohortSha256' | 'environmentSha256' | 'historyProtocolSha256', unknown>>;
type Route = Binding & {executionPath?: unknown; environment?: unknown; protocol?: unknown};
type BoundaryRow = Parameters<typeof assessBoundaries>[0][number];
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
type ReopenOriginals = {measurements?: Buffer; children?: Parameters<typeof assessPythonOriginalReceipts>[2];
  configs?: ReadonlyMap<string, Buffer | undefined>};
type RetainedDiagnostics = Record<string, RetainedBoundary | undefined> & {reopen?: ReopenOriginals};
const bindingFields = ['sourceSha', 'cohortSha256', 'environmentSha256'] as const;

export async function assessPythonDiagnostics(stage: Stage, platform: string, reports: ReadonlyMap<string, Report>,
  savedHistory: ReturnType<typeof admittedPythonSavedRunHistory>, originals: RetainedDiagnostics | undefined,
  operations: readonly string[]) {
  const history: Parameters<typeof assessHistory>[0][number][] = [];
  const boundaries: BoundaryRow[] = [];
  const structure: Record<string, ReturnType<typeof assessStructure>> = {};
  const chunks: Record<string, ReturnType<typeof assessChunks>> = {};
  const diagnosticProcesses: Record<string, ReturnType<typeof verifyPythonBoundaryOriginals>> = {};
  let reopenDiagnostic: Awaited<ReturnType<typeof verifyPythonReopenOriginals>> | undefined;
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
              requireValue(operation === 'cold-existing', 'Foreign Saved reopen diagnostic operation');
              reopenDiagnostic = await verifyPythonReopenOriginals(stage, platform, row, report, originals?.reopen);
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

async function verifyPythonReopenOriginals(stage: Stage, platform: string, boundary: BoundaryRow, measured: Route,
  retained: ReopenOriginals | undefined) {
  if (!retained?.measurements) return outcome([], ['original cold Saved reopen diagnostic report']);
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const report = JSON.parse(decoder.decode(retained.measurements)) as Route & {reopen?: {boundary?: unknown}};
  requireValue(report && ([...bindingFields, 'historyProtocolSha256', 'executionPath'] as const)
    .every(key => report[key] === measured[key]) && isDeepStrictEqual(report.environment, measured.environment) &&
    isDeepStrictEqual(report.protocol, measured.protocol) && isDeepStrictEqual(report.reopen?.boundary, boundary),
  'Foreign cold Saved reopen cohort, protocol or boundary');
  const cohort = {package_version:'0.0.3',source_sha:stage.sourceSha,platform,
    module_sha256:stage.python.runtime?.moduleSha256,image_sha256:stage.python.runtime?.imageSha256};
  const original = await assessPythonSavedReopenEvidence(report,cohort,async member => {
    const match = /^(seed|0)(-config[.]json|-child[.]json|[.]command[.]json)$/u.exec(member);
    requireValue(match, 'Foreign Saved reopen original member');
    const label = match[1]!;
    const rows = retained.children?.get(label);
    const bytes = match[2] === '-config.json' ? retained.configs?.get(label)
      : match[2] === '-child.json' ? rows?.sample : rows?.wait;
    requireValue(bytes, 'Missing original Saved reopen process file: ' + member);
    return JSON.parse(decoder.decode(bytes)) as unknown;
  }, {interpreter:stage.python.interpreter,consumer:stage.python.consumer});
  return {...original,reportSha256:createHash('sha256').update(retained.measurements).digest('hex')};
}
