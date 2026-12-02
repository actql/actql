import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {open, readdir} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import pythonCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import {operationTargets} from './operation-performance.mjs';
import {digest, requireValue} from './operation-performance-sample-summary.mjs';
import {pythonReleaseLatencyApplies} from './python-release-latency-policy.mjs';
import {assessPythonReleaseProcess, isSeededPythonColdOperation} from './operation-performance-python-seeded-cold.mjs';
import {pythonCancellationPhaseFiles, pythonCancellationPhaseLimit, verifyPythonCancellationPhases}
  from './python-performance-artifact.mjs';

type JsonObject = Record<string, unknown>;
type ChildFiles = {sample?: Buffer; wait?: Buffer};
type ProcessFiles = {stdout?: Buffer; stderr?: Buffer; wait?: Buffer};
type OperationEvidence = {children: Map<string, ChildFiles>; stream?: Buffer | undefined};
type BoundaryEvidence = Record<string, ProcessFiles | {measurements: Buffer; children: Map<string, ChildFiles>;
  configs: ReadonlyMap<string, Buffer | undefined>}>;
type DiagnosticFiles = ProcessFiles & {attempt?: Buffer; observation?: Buffer};
type RetainedEvidence = Record<string, OperationEvidence | BoundaryEvidence | DiagnosticFiles>;
type SqliteInput = {observationText?: string; status?: unknown; result?: unknown; freshRun?: unknown};

const reportLimit = 16 * 1024 ** 2;
const sidecarLimit = 4 * 1024 ** 2;
const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

function readJsonObject(bytes: Buffer, message: string): JsonObject {
  const value: unknown = JSON.parse(bytes.toString('utf8'));
  requireValue(value !== null && typeof value === 'object' && !Array.isArray(value), message);
  return value as JsonObject;
}

export const pythonWarmOperations = Object.freeze(Object.keys(operationTargets).filter(name => name.startsWith('warm-')));
export const pythonFreshSqliteOperations = Object.freeze(['warm-select', ...Object.keys(pythonCases.queries)]);
const priorPythonOperations = Object.freeze(['first-init', 'cold-existing', ...pythonWarmOperations]);
const currentPythonOperations = Object.freeze(['first-init', 'cold-existing', 'cold-new-run', ...pythonWarmOperations]);
export const pythonReleaseOperations = (packageVersion: unknown): readonly string[] =>
  pythonReleaseLatencyApplies(packageVersion) ? currentPythonOperations : priorPythonOperations;
export const pythonDiagnosticSections = Object.freeze(['structure', 'history', 'chunks', 'boundaries'] as const);

type QueryCase = {text: string; expected: readonly Readonly<Record<string, unknown>>[]; options?: Readonly<Record<string, unknown>>; sqlite: unknown};
const queries = pythonCases.queries as Readonly<Record<string, QueryCase>>;

export function pythonQueryCase(operation: string): QueryCase {
  return queries[operation] ?? pythonCases.seed;
}

export function pythonOperationCase(operation: string) {
  const query = pythonQueryCase(operation);
  return {operation, text: query.text, resultName: pythonCases.resultName, options: query.options ?? {},
    expected: operation === 'warm-status' ? pythonCases.statusExpected : query.expected};
}

export const retainedPythonSqliteReceipts = Object.freeze({'warm-status': 'status', 'warm-result': 'result'});

export function freshSqliteControlVersion(kind: unknown) {
  const selected = typeof kind === 'string' && /^ordinary-python-sqlite-fresh-owner-control\/([1-9]|1[0-9]|2[0-2])$/u.exec(kind);
  return selected ? Number(selected[1]) : 0;
}

export const pythonBoundaryDiagnostics = Object.freeze({
  'warm-select': {name: 'publication-reply-loss', fixture: 'python-local-public-success-abi.py',
    selection: (state: string, source: string) => [source, state, 'installed-commit-unknown']},
  'warm-result': {name: 'saved-continuation', fixture: 'python-local-saved-continuation.py',
    selection: (state: string, source: string) => [state, '--installed-continuation', source]},
});

export function pythonProcessChildren(name: string, report: JsonObject) {
  const observations: readonly unknown[] = Array.isArray(report.observations) ? report.observations : [];
  const children = new Map(observations.map((child, index) => [String(index), child]));
  if (isSeededPythonColdOperation(name)) children.set('seed', report.seedFailed ? report.failedObservation : report.seed);
  if (report.firstFailure && !report.seedFailed) children.set(String(observations.length), report.failedObservation);
  return children;
}

async function readEvidence(path: string, limit: number) {
  let original;
  try {
    original = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    const metadata = await original.stat();
    requireValue(metadata.isFile() && metadata.size <= limit, 'Expected bounded regular Python sample evidence');
    const buffer = Buffer.alloc(metadata.size + 1);
    let offset = 0;
    while (offset < buffer.length) {
      const {bytesRead} = await original.read(buffer, offset, buffer.length - offset, offset);
      if (!bytesRead) break;
      offset += bytesRead;
    }
    requireValue(offset === metadata.size, 'Python sample evidence changed during read');
    return buffer.subarray(0, offset);
  } catch (error) {
    if (!(error instanceof Error && 'code' in error && error.code === 'ENOENT')) throw error;
  } finally {
    await original?.close();
  }
}

function present<Key extends string>(key: Key, bytes: Buffer | undefined): Partial<Record<Key, Buffer>> {
  return bytes === undefined ? {} : {[key]: bytes} as Record<Key, Buffer>;
}

async function readProcessFiles(path: string): Promise<ProcessFiles> {
  return {
    ...present('stdout', await readEvidence(path + '.stdout', sidecarLimit)),
    ...present('stderr', await readEvidence(path + '.stderr', sidecarLimit)),
    ...present('wait', await readEvidence(path + '.command.json', reportLimit)),
  };
}

async function readPythonChildReceipts(directory: string, labels: Iterable<string>) {
  const children = new Map<string, ChildFiles>();
  const retainedLabels = new Set(labels);
  // A previously saved report can end before the next child receipt does.
  // Discover sidecars independently so that receipt is visible to the assessor.
  for (const entry of (await readdir(directory)).sort()) {
    const suffix = ['-child.json', '.command.json'].find(candidate => entry.endsWith(candidate));
    if (suffix !== undefined) retainedLabels.add(entry.slice(0, -suffix.length));
  }
  let remaining = reportLimit;
  for (const label of retainedLabels) {
    const sample = await readEvidence(join(directory, label + '-child.json'), remaining);
    remaining -= sample?.length ?? 0;
    const wait = await readEvidence(join(directory, label + '.command.json'), remaining);
    remaining -= wait?.length ?? 0;
    children.set(label, {...present('sample', sample), ...present('wait', wait)});
  }
  return children;
}

export async function readPythonSqliteControls(directory: string) {
  const controls: {
    retained: Record<string, SqliteInput>;
    freshRuns: Record<string, SqliteInput>;
    files: Record<string, {observationSha256: string; receiptSha256?: string;
      format?: 'physical-owner-fresh' | 'physical-owner-status' | 'physical-owner-result'}>;
    ownedFreshReplayText?: string;
    ownedFreshReplayByOperation?: Record<string, string>;
    ownedStatusReplayText?: string;
    ownedStatusPolicyText?: string;
    ownedStatusCancellation?: ReturnType<typeof verifyPythonCancellationPhases>;
    ownedResultReplayText?: string;
    ownedResultPolicyText?: string;
  } = {retained: {}, freshRuns: {}, files: {}};
  const readSqlite = async (operation: string, field: 'status' | 'result' | 'freshRun', subdirectory: string): Promise<SqliteInput> => {
    const path = join(directory, operation);
    const observation = await readEvidence(join(path, 'observation.json'), sidecarLimit);
    if (!observation) return {};
    const selected: SqliteInput = {observationText: observation.toString('utf8')};
    const files: (typeof controls.files)[string] = {observationSha256: hash(observation)};
    const receipt = await readEvidence(join(path, subdirectory, 'receipt.json'), sidecarLimit);
    if (receipt) {
      selected[field] = JSON.parse(receipt.toString('utf8')) as unknown;
      files.receiptSha256 = hash(receipt);
    }
    controls.files[operation] = files;
    return selected;
  };
  requireValue(!(await readEvidence(join(directory, 'observation.json'), sidecarLimit)),
    'Use separate original retained Python SQLite observations');
  const ownedStatus = await readEvidence(join(directory, 'warm-status', 'physical-owner-replay.json'), sidecarLimit);
  if (ownedStatus) controls.ownedStatusReplayText = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(ownedStatus);
  const statusPolicy = await readEvidence(join(directory, 'warm-status', 'policy.json'), 64 * 1024);
  if (statusPolicy) controls.ownedStatusPolicyText = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(statusPolicy);
  const ownedResult = await readEvidence(join(directory, 'warm-result', 'physical-owner-replay.json'), sidecarLimit);
  if (ownedResult) controls.ownedResultReplayText = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(ownedResult);
  const resultPolicy = await readEvidence(join(directory, 'warm-result', 'policy.json'), 64 * 1024);
  if (resultPolicy) controls.ownedResultPolicyText = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(resultPolicy);

  for (const [operation, receipt] of Object.entries(retainedPythonSqliteReceipts)) {
    const selected = await readSqlite(operation, receipt, receipt);
    if (selected.observationText !== undefined) controls.retained[operation] = selected;
  }
  if (ownedStatus && controls.ownedStatusReplayText !== undefined) {
    const status = readJsonObject(ownedStatus, 'Expected original physical SQLite status evidence');
    const envelope = status.matchedStatusControl as JsonObject | undefined;
    const receiptText = envelope?.receiptText;
    if (envelope?.kind === 'ordinary-python-needed-sqlite-status-control/2' && typeof receiptText === 'string') {
      const receipt = Buffer.from(receiptText, 'utf8');
      const original = readJsonObject(receipt, 'Expected original SQLite status child receipt');
      if (original.purpose === 'release-control') {
        controls.files['warm-status'] = {observationSha256: hash(ownedStatus), receiptSha256: hash(receipt),
          format: 'physical-owner-status'};
        const root = dirname(directory);
        const archive = await readEvidence(join(root, 'archive.json'), sidecarLimit);
        if (archive) {
          const evidence = readJsonObject(archive, 'Expected original Python wheel archive binding');
          if (evidence.producerCancellation !== undefined) {
            const {sourceSha, platform, manifestSha256, producerAcceptanceSha256} = evidence;
            requireValue(typeof sourceSha === 'string' && typeof platform === 'string' &&
              typeof manifestSha256 === 'string' && digest(manifestSha256) && digest(producerAcceptanceSha256),
            'Foreign original Python cancellation archive identity');
            const packages = join(root, 'packages');
            const acceptance = await readEvidence(join(packages, 'acceptance.json'), sidecarLimit);
            requireValue(acceptance && hash(acceptance) === producerAcceptanceSha256,
              'Foreign original Python cancellation acceptance bytes');
            const phases = Object.fromEntries(await Promise.all(pythonCancellationPhaseFiles.map(async file => {
              const bytes = await readEvidence(join(packages, file), pythonCancellationPhaseLimit);
              requireValue(bytes, 'Missing retained ordinary Python cancellation phase: ' + file);
              return [file, bytes] as const;
            })));
            const proof = verifyPythonCancellationPhases(acceptance, phases, {sourceSha, platform, manifestSha256,
              version: '0.0.3'});
            requireValue(isDeepStrictEqual(evidence.producerCancellation, proof),
              'Foreign original Python cancellation phase digests');
            controls.ownedStatusCancellation = proof;
          }
        }
      }
    }
  }
  if (ownedResult) {
    const original = readJsonObject(ownedResult, 'Expected original physical SQLite Result evidence');
    const childKind = original.kind === 'ordinary-python-owned-result-replay/16' ? 'ordinary-python-sqlite-result-child/9'
      : original.kind === 'ordinary-python-owned-result-replay/15' ? 'ordinary-python-sqlite-result-child/8'
      : original.kind === 'ordinary-python-owned-result-replay/14' ? 'ordinary-python-sqlite-result-child/7'
      : original.kind === 'ordinary-python-owned-result-replay/13' ? 'ordinary-python-sqlite-result-child/6'
      : original.kind === 'ordinary-python-owned-result-replay/12' ? 'ordinary-python-sqlite-result-child/5' : undefined;
    if (childKind && original.purpose === 'release-population') {
      const envelope = original.matchedResultControl as JsonObject | undefined;
      const wait = envelope?.wait as JsonObject | undefined;
      const text = envelope?.receiptText;
      requireValue(envelope?.kind === 'ordinary-python-sqlite-result-control/1' && typeof text === 'string',
        'Missing release SQLite Result child receipt');
      const bytes = Buffer.from(text, 'utf8');
      const receipt = readJsonObject(bytes, 'Expected original SQLite Result child receipt');
      requireValue(wait?.receiptSha256 === hash(bytes) && receipt.kind === childKind &&
        receipt.purpose === 'release-control' && controls.retained['warm-result'] === undefined,
      'Foreign or ambiguous original SQLite Result child receipt');
      controls.files['warm-result'] = {observationSha256: hash(ownedResult), receiptSha256: hash(bytes),
        format: 'physical-owner-result'};
    }
  }
  for (const operation of pythonFreshSqliteOperations) {
    const selected = await readSqlite(operation, 'freshRun', 'fresh-run');
    if (selected.observationText !== undefined) controls.freshRuns[operation] = selected;
    const owned = await readEvidence(join(directory, operation, 'physical-owner-replay.json'), sidecarLimit);
    if (owned === undefined) continue;
    const report = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(owned);
    if (operation === 'warm-select') controls.ownedFreshReplayText = report;
    else (controls.ownedFreshReplayByOperation ??= {})[operation] = report;
    const original = readJsonObject(owned, 'Expected original physical SQLite fresh evidence');
    if (original.purpose !== 'release-population') continue;
    const envelope = original.matchedFreshControl as JsonObject | undefined;
    const wait = envelope?.wait as JsonObject | undefined;
    const text = envelope?.receiptText;
    const version = freshSqliteControlVersion(envelope?.kind);
    requireValue(original.kind === 'ordinary-python-public-owner-structure/4' && original.operation === operation &&
      original.packageVersion === '0.0.3' && version >= 4 &&
      typeof text === 'string' && Buffer.byteLength(text) <= (version >= 6 ? 384 : 256) * 1024,
    'Missing original release SQLite fresh child receipt');
    const bytes = Buffer.from(text, 'utf8');
    const receipt = readJsonObject(bytes, 'Expected original SQLite fresh child receipt');
    const receiptSha256 = hash(bytes);
    requireValue(wait?.receiptSha256 === receiptSha256 && receipt.kind === `ordinary-python-sqlite-fresh-owner-child/${version}` &&
      receipt.purpose === 'release-control' && receipt.operation === operation && receipt.packageVersion === original.packageVersion &&
      (['source', 'platform', 'cohortSha256'] as const).every(field => receipt[field] === original[field]) &&
      controls.freshRuns[operation] === undefined,
    'Foreign or ambiguous original SQLite fresh release control');
    controls.files[operation] = {observationSha256: hash(owned), receiptSha256, format: 'physical-owner-fresh'};
  }
  return controls;
}

export async function readPythonMeasurementOriginal(directory: string, name: string) {
  const measurements = await readEvidence(join(directory, 'measurements.json'), reportLimit);
  if (!measurements) return undefined;
  const report = readJsonObject(measurements, `Expected a Python ${name} measurement object`);
  const retained: OperationEvidence = {children: await readPythonChildReceipts(directory, pythonProcessChildren(name, report).keys())};
  if (name.startsWith('warm-')) retained.stream = await readEvidence(join(directory, '0-samples.jsonl'), sidecarLimit);
  return {report, measurementSha256: hash(measurements), retained};
}

export async function assessOriginalPythonProcesses(directory: string, stage: {sourceSha?: unknown; python: {
  manifestSha256?: unknown; interpreter?: unknown; consumer?: unknown}}, platform: string,
  reports: Readonly<Record<string, JsonObject>>) {
  const operations = pythonReleaseOperations('0.0.3').filter(operation => Object.hasOwn(reports,operation));
  if (!operations.length) return {};
  const cohortPath = join(dirname(directory),'packages/cohort/cohort.json');
  const original = await readEvidence(cohortPath,sidecarLimit);
  requireValue(original && hash(original) === stage.python.manifestSha256, 'Foreign original Python release wheel cohort bytes');
  const cohort = readJsonObject(original,'Expected the original Python release cohort');
  requireValue(cohort.source_sha === stage.sourceSha && cohort.platform === platform && cohort.package_version === '0.0.3',
    'Foreign signed Python release source, platform or version');
  const {interpreter, consumer} = stage.python;
  requireValue(typeof interpreter === 'string' && isAbsolute(interpreter) &&
    typeof consumer === 'string' && isAbsolute(consumer), 'Missing original staged Python installation');
  const values = await Promise.all(operations.map(async name => {
    let remaining = reportLimit;
    const result = await assessPythonReleaseProcess(reports[name], name, cohort, async member => {
      const raw = await readEvidence(join(directory,name,member),Math.min(sidecarLimit,remaining));
      requireValue(raw, 'Missing original Python process member: ' + member);
      remaining -= raw.length;
      const evidence = readJsonObject(raw,'Expected an original Python process observation');
      if (member.endsWith('.command.json')) requireValue(evidence.executable === interpreter,
        'Original wait used a foreign interpreter');
      if (member.endsWith('-config.json')) requireValue(evidence.venv === dirname(dirname(interpreter)) &&
        evidence.consumer === consumer, 'Original child configuration used a foreign installation');
      return evidence;
    });
    return [name,result] as const;
  }));
  return Object.fromEntries(values);
}

export async function readPythonReleaseEvidence(measurementDirectory: string, savedRunHistory: string | undefined,
  profilePath: string | undefined, profileDigest: string | undefined, packageVersion: unknown) {
  const reports: Record<string, JsonObject> = {};
  const measurementReports: Record<string, string> = {}, diagnosticReports: Record<string, string> = {};
  const boundaryDiagnostics: BoundaryEvidence = {};
  const retainedSamples: RetainedEvidence = {boundaryDiagnostics};
  for (const name of pythonReleaseOperations(packageVersion)) {
    const directory = join(measurementDirectory, name);
    const original = await readPythonMeasurementOriginal(directory, name);
    if (!original) continue;
    const {report, measurementSha256, retained} = original;
    reports[name] = report;
    measurementReports[name] = measurementSha256;
    retainedSamples[name] = retained;
    // Instrumented diagnostics are collected separately from raw wall/CPU samples.
    const diagnostic = await readEvidence(join(directory, 'diagnostics.json'), sidecarLimit);
    const evidence = diagnostic ? readJsonObject(diagnostic, 'Unknown Python diagnostic section') : {};
    requireValue(Object.keys(evidence).every(section => pythonDiagnosticSections.some(name => section === name)),
      'Unknown Python diagnostic section');
    for (const section of pythonDiagnosticSections) {
      requireValue(!Object.hasOwn(report, section),
        Object.hasOwn(evidence, section) ? `Duplicate Python ${name} ${section}`
          : `Python ${name} ${section} requires a separate diagnostic report`);
    }
    if (diagnostic) diagnosticReports[name] = hash(diagnostic);
    Object.assign(report, evidence);
  }
  const root = dirname(measurementDirectory);
  for (const [operation, {name}] of Object.entries(pythonBoundaryDiagnostics)) {
    const path = join(root, 'diagnostic-' + name, name);
    boundaryDiagnostics[operation] = await readProcessFiles(path);
  }
  const reopenDirectory = join(root, 'diagnostic-reopen');
  const reopenMeasurements = await readEvidence(join(reopenDirectory, 'measurements.json'), reportLimit);
  if (reopenMeasurements) {
    const children = await readPythonChildReceipts(reopenDirectory, ['seed', '0']);
    const configs = new Map(await Promise.all(['seed','0'].map(async label =>
      [label,await readEvidence(join(reopenDirectory,label + '-config.json'),sidecarLimit)] as const)));
    boundaryDiagnostics.reopen = {measurements: reopenMeasurements, children, configs};
  }
  if (savedRunHistory) {
    const directory = savedRunHistory;
    retainedSamples.savedRunHistory = {
      ...present('attempt', await readEvidence(join(directory, 'history-attempt.json'), sidecarLimit)),
      ...present('observation', await readEvidence(join(directory, 'history-observation.json'), sidecarLimit)),
      ...present('stdout', await readEvidence(join(directory, 'saved-run-history.stdout'), sidecarLimit)),
      ...present('wait', await readEvidence(join(directory, 'saved-run-history.command.json'), reportLimit)),
    };
  }
  const journalDirectory = join(root, 'diagnostic-journal-row-transport');
  retainedSamples.journalRowTransport = {
    ...present('observation', await readEvidence(join(journalDirectory, 'observation.json'), sidecarLimit)),
    ...await readProcessFiles(join(journalDirectory, 'journal-row-transport')),
  };
  const savedStreamDirectory = join(root, 'diagnostic-public-saved-stream');
  retainedSamples.publicSavedStream = {
    ...present('attempt', await readEvidence(join(savedStreamDirectory, 'attempt.json'), sidecarLimit)),
    ...present('observation', await readEvidence(join(savedStreamDirectory, 'observation.json'), sidecarLimit)),
    ...await readProcessFiles(join(savedStreamDirectory, 'public-saved-stream')),
  };
  requireValue(Boolean(profilePath) === Boolean(profileDigest), 'Expected both the frozen Python SQLite profile and producer digest');
  let sqliteProfile: JsonObject | undefined;
  if (profilePath) {
    const file = await readEvidence(profilePath, sidecarLimit);
    requireValue(file && digest(profileDigest) && hash(file) === profileDigest,
      'Foreign retained Python SQLite profile bytes');
    sqliteProfile = readJsonObject(file, 'Expected a retained Python SQLite profile object');
  }
  return {reports, retainedSamples, measurementReports, diagnosticReports, sqliteProfile, profileDigest};
}
