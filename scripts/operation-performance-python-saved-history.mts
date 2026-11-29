import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import {pythonOperationCase} from './operation-performance-python-input.mjs';
import {matchesPythonWheelRuntime} from './operation-performance-python-stream.mjs';
import {historySizes} from './operation-performance-work.mjs';
import {digest, evidenceHash, integer, nonempty, outcome, requireValue} from './operation-performance-sample-summary.mjs';

type Stage = {python: {interpreter?: unknown; runtime?: Parameters<typeof matchesPythonWheelRuntime>[0]}};
type Report = {sourceSha?: unknown; cohortSha256?: unknown; environmentSha256?: unknown; environment?: unknown};
type Attempt = Report & {kind?: unknown; interpreter?: unknown; moduleSha256?: unknown; imageSha256?: unknown;
  operation?: unknown; fixture: ReturnType<typeof pythonOperationCase>; levels: number[]};
type Original = Report & {operation?: unknown; fixture?: unknown; measurements?: unknown; process?: unknown; cleanup?: unknown};
type Wait = {pid?: unknown; executable?: unknown; code: number; stdout?: unknown; args?: unknown; cwd?: unknown};
type Inventory = {factSha256?: string; sqliteGeneration?: unknown; members: number; completeScans: number;
  unmatchedScopes: number; comparedRows: number; trailingChecks: number};
type Event = {phase: string; pid: number; source?: unknown; module?: unknown; image?: unknown; query?: unknown;
  resultName?: unknown; levels?: number[]; size: number; completed?: unknown; retainedRuns?: unknown; rows?: unknown;
  targetRun?: string; targetRow?: {generation?: unknown; sha256?: unknown};
  executedSelects: number; boundedBodySelects: number; bodyReadPorts: number; targetRunBodyReads: number;
  unrelatedRunBodyReads: number; physicalNamespaces?: Record<string, number>; settingsInventory?: Inventory};
type OriginalFiles = Partial<Record<'attempt' | 'observation' | 'stdout' | 'stderr' | 'wait', Buffer>>;
type HistoryRow = {operation: 'warm-result'; size: number; supported: true; fixtureSha256: string;
  databaseReads: number; targetRowsRead: number; unrelatedRunRows: number};

function pythonSavedHistoryAttempt(stage: Stage, report: Report, bytes: Buffer, decoder: TextDecoder) {
  const attempt = JSON.parse(decoder.decode(bytes)) as Attempt;
  requireValue(attempt?.kind === 'ordinary-python-saved-history-attempt' &&
    attempt.sourceSha === report.sourceSha && attempt.cohortSha256 === report.cohortSha256 &&
    attempt.environmentSha256 === report.environmentSha256 && isDeepStrictEqual(attempt.environment, report.environment) &&
    attempt.interpreter === stage.python.interpreter && nonempty(attempt.interpreter) &&
    digest(attempt.moduleSha256) && digest(attempt.imageSha256) &&
    attempt.operation === 'warm-result' && isDeepStrictEqual(attempt.fixture, pythonOperationCase('warm-result')) &&
    Array.isArray(attempt.levels) && attempt.levels.length > 0 &&
    isDeepStrictEqual(attempt.levels, historySizes.slice(0, attempt.levels.length)),
  'Foreign Python Saved Run history attempt');
  requireValue(matchesPythonWheelRuntime(stage.python.runtime, attempt.moduleSha256, attempt.imageSha256),
    'Foreign Python Saved Run history attempt module or AOT image');
  return attempt;
}

function matchPythonSavedHistoryProcess(attempt: Attempt, process: Event | undefined): asserts process is Event {
  requireValue(process?.phase === 'installed' && integer(process.pid) && process.pid > 0 &&
    process.source === attempt.sourceSha && process.module === attempt.moduleSha256 && process.image === attempt.imageSha256 &&
    process.query === attempt.fixture.text && process.resultName === attempt.fixture.resultName &&
    isDeepStrictEqual(process.levels, attempt.levels), 'Foreign Python Saved Run history attempt process');
}

function reportedPythonSavedHistoryProgress(attempt: Attempt, retained: OriginalFiles, decoder: TextDecoder) {
  // A killed child can leave the final JSON line incomplete. Only inspect
  // newline-terminated events, and never project them into assessment rows.
  const {stdout} = retained;
  const end = stdout?.lastIndexOf(10) ?? -1;
  const events = !stdout || end < 0 ? [] : decoder.decode(stdout.subarray(0, end)).split('\n').map(line => JSON.parse(line) as Event);
  const process = events[0];
  if (events.length) matchPythonSavedHistoryProcess(attempt, process);
  const last = events.at(-1);
  requireValue(last === undefined || ['installed', 'populate', 'populated', 'read', 'observed', 'closed'].includes(last?.phase),
    'Invalid reported Python Saved Run history phase');
  if (last && ['populate', 'populated', 'read', 'observed'].includes(last.phase)) {
    requireValue(attempt.levels.includes(last.size), 'Foreign Python Saved Run history depth');
  }
  if (last && ['populate', 'populated'].includes(last.phase)) {
    requireValue(integer(last.completed) && last.completed <= last.size, 'Invalid reported Python Saved Run history population');
  }
  const wait = retained.wait && (JSON.parse(decoder.decode(retained.wait)) as Wait);
  if (wait) requireValue(process && wait.pid === process.pid && wait.executable === attempt.interpreter &&
    Number.isSafeInteger(wait.code) && wait.stdout === decoder.decode(retained.stdout),
  'Python Saved Run history progress differs from the original interpreter wait');
  return {requestedLevels: attempt.levels, ...(process ? {processPid: process.pid} : {}),
    ...(last ? {lastReportedPhase: {phase: last.phase, size: last.size, completed: last.completed}} : {}),
    ...(wait ? {waitExitCode: wait.code} : {})};
}

export function admittedPythonSavedRunHistory(stage: Stage, report: Report | undefined, retained: OriginalFiles | undefined) {
  const rows: HistoryRow[] = [];
  const artifacts: Record<string, string> = {};
  if (retained === undefined) return {rows, receipt: outcome([], ['original Saved Run history attempt and observations'])};
  for (const [name, bytes] of Object.entries(retained)) {
    if (bytes) artifacts[name] = createHash('sha256').update(bytes).digest('hex');
  }
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  const attempt = report && retained.attempt && pythonSavedHistoryAttempt(stage, report, retained.attempt, decoder);
  if (!retained.observation || !retained.stdout || !retained.wait || !retained.attempt) {
    const progress = attempt ? reportedPythonSavedHistoryProgress(attempt, retained, decoder) : undefined;
    const missing = [];
    if (!retained.attempt) missing.push('original Saved Run history attempt');
    if (!retained.observation || !retained.stdout || !retained.wait) {
      missing.push('original Saved Run history observation, stdout and wait receipt');
    }
    return {rows, receipt: outcome([], missing, {artifacts, ...(progress ? {progress} : {})})};
  }
  if (!report) {
    return {rows, receipt: outcome([], ['same-candidate public warm-result report'], {artifacts})};
  }
  requireValue(attempt, 'Missing original Python Saved Run history attempt');
  const original = JSON.parse(decoder.decode(retained.observation)) as Original;
  const raw = decoder.decode(retained.stdout);
  const wait = JSON.parse(decoder.decode(retained.wait)) as Wait;
  requireValue(raw.endsWith('\n') && wait.stdout === raw && wait.code === 0 &&
    integer(wait.pid) && wait.pid > 0 && nonempty(stage.python.interpreter) && wait.executable === stage.python.interpreter,
  'Saved Run history differs from the original successful interpreter wait');
  const events = raw.slice(0, -1).split('\n').map(line => JSON.parse(line) as Event);
  const expected = pythonOperationCase('warm-result');
  const process = events.shift();
  requireValue(matchesPythonWheelRuntime(stage.python.runtime, process?.module, process?.image),
    'Foreign Python Saved Run history process module or AOT image');
  matchPythonSavedHistoryProcess(attempt, process);
  const cleanup = events.pop();
  requireValue(original.sourceSha === report.sourceSha && original.cohortSha256 === report.cohortSha256 &&
    original.environmentSha256 === report.environmentSha256 && isDeepStrictEqual(original.environment, report.environment) &&
    original.operation === 'warm-result' && isDeepStrictEqual(original.fixture, expected),
  'Foreign Python Saved Run history fixture or release environment');
  const levels = process?.levels;
  requireValue(process?.phase === 'installed' && isDeepStrictEqual(original.process, process) &&
    process.pid === wait.pid && process.source === original.sourceSha && digest(process.module) && digest(process.image) &&
    process.query === expected.text && process.resultName === expected.resultName &&
    Array.isArray(levels) && levels.length > 0 && isDeepStrictEqual(levels, historySizes.slice(0, levels.length)) &&
    Array.isArray(wait.args) && wait.args[0] === '-I' && wait.args[1] === '-B' &&
    typeof wait.args[2] === 'string' && wait.args[2].endsWith('/scripts/fixtures/python-local-saved-run-history.py') &&
    wait.args[3] === wait.cwd + '/state' && wait.args[4] === original.sourceSha &&
    isDeepStrictEqual(wait.args.slice(5), levels.map(String)) &&
    isDeepStrictEqual(cleanup, {phase: 'closed', firstClose: true}) && isDeepStrictEqual(original.cleanup, cleanup),
  'Missing original Python Saved Run history process or first close');
  let index = 0, completed = 0;
  let target: Event | undefined;
  const measurements = [];
  const settingsChecks = [];
  const fixtureSha256 = evidenceHash(expected);
  for (const size of levels) {
    requireValue(isDeepStrictEqual(events[index++], {phase: 'populate', size, completed}),
      'Missing original Saved Run history population');
    while (completed < size) {
      requireValue(isDeepStrictEqual(events[index++], {phase: 'populated', size, completed: ++completed}),
        'Missing original completed unrelated Run');
    }
    requireValue(isDeepStrictEqual(events[index++], {phase: 'read', size}), 'Missing original Saved Run history read');
    const row = events[index++];
    const columns = ['executedSelects', 'boundedBodySelects', 'bodyReadPorts', 'targetRunBodyReads', 'unrelatedRunBodyReads'] as const;
    requireValue(row?.phase === 'observed' && row.size === size && row.retainedRuns === size + 1 &&
      isDeepStrictEqual(row.rows, expected.expected) && /^sha256:[a-f0-9]{64}$/u.test(row.targetRun ?? '') &&
      typeof row.targetRow?.generation === 'string' && /^(?:0|[1-9][0-9]{0,18})$/u.test(row.targetRow.generation) &&
      digest(row.targetRow?.sha256) && columns.every(key => integer(row[key])) &&
      row.bodyReadPorts > 0 && row.bodyReadPorts === row.boundedBodySelects && row.bodyReadPorts <= row.executedSelects &&
      row.targetRunBodyReads > 0 && row.physicalNamespaces?.client_runs === row.targetRunBodyReads + row.unrelatedRunBodyReads &&
      Object.values(row.physicalNamespaces).every(integer) &&
      Object.values(row.physicalNamespaces).reduce((sum, count) => sum + count, 0) <= row.bodyReadPorts,
    'Invalid original Saved Run history SQLite counters');
    target ??= row;
    requireValue(row.targetRun === target.targetRun && isDeepStrictEqual(row.targetRow, target.targetRow),
      'The original Saved target changed with unrelated history');
    measurements.push(row);
    // SQL prepares, full validation and unrelated Effect coverage have not
    // been observed by this physical SQLite fixture. They remain missing.
    rows.push({operation: 'warm-result', size, supported: true, fixtureSha256,
      databaseReads: row.executedSelects, targetRowsRead: row.targetRunBodyReads, unrelatedRunRows: row.unrelatedRunBodyReads});
    const inventory = row.settingsInventory;
    requireValue((inventory === undefined) === (target.settingsInventory === undefined),
      'The original settings inventory observation coverage changed with history');
    if (inventory !== undefined) {
      requireValue(inventory && digest(inventory.factSha256) && inventory.sqliteGeneration === '0' &&
        (['members', 'completeScans', 'unmatchedScopes', 'comparedRows', 'trailingChecks'] as const).every(key => integer(inventory[key])) &&
        inventory.members > 0 && inventory.comparedRows === inventory.members * inventory.completeScans &&
        inventory.trailingChecks === inventory.completeScans &&
        inventory.comparedRows <= (row.physicalNamespaces?.client_local_settings ?? 0) &&
        inventory.comparedRows + inventory.trailingChecks <= row.bodyReadPorts,
      'Invalid original Saved Run history settings inventory counts');
      const original = target.settingsInventory;
      requireValue(original && inventory.factSha256 === original.factSha256 && inventory.members === original.members,
        'The original settings inventory changed with unrelated history');
      if (inventory.completeScans > 0) settingsChecks.push({
        id: `warm-result history ${size} settings membership`, operation: 'warm-result',
        fullChecks: [{kind: 'configuration-inventory' as const, fact: inventory.factSha256,
          revision: inventory.sqliteGeneration, required: true, fullCalls: inventory.completeScans}],
      });
    }
  }
  requireValue(index === events.length && isDeepStrictEqual(original.measurements, measurements),
    'Saved Run history summary differs from the original observations');
  return {rows, settingsChecks, receipt: {artifacts, levels, targetRun: target!.targetRun, measurements, firstClose: true}};
}
