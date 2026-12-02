import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import pythonCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import {requireValue, latencySummary,
  digest, evidenceHash, outcome} from './operation-performance-sample-summary.mjs';
import {assessLatencyTarget, operationTargets} from './operation-performance.mjs';
import {assessPythonSavedStream} from './operation-performance-python-stream.mjs';
import {pythonReleaseLatencyLimits, pythonReleaseLatencyProfile} from './python-release-latency-policy.mjs';
import {assessOriginalPythonProcesses, pythonOperationCase, pythonReleaseOperations,
  readPythonReleaseEvidence, readPythonSqliteControls}
  from './operation-performance-python-input.mjs';
import {describePythonSqliteComparison, pythonPlatformEnvironment,
  pythonSqliteProfile, validatePythonInterpreterIdentity} from './operation-performance-python-sqlite-profile.mjs';
import {assessPythonOriginalReceipts, assessPythonWarmSampleStream} from './operation-performance-python-samples.mjs';
import {assessPythonJournalRowTransport}
  from './operation-performance-python-diagnostic-originals.mjs';
import {isSeededPythonColdOperation} from './operation-performance-python-seeded-cold.mjs';
import {assessPythonSqliteControls} from './operation-performance-python-sqlite-controls.mjs';
export {assessPythonSqliteControls} from './operation-performance-python-sqlite-controls.mjs';
import {assessPythonWarmRunHistory, assessPythonWarmDeliveryPopulation}
  from './operation-performance-python-population.mjs';
import {admittedPythonSavedRunHistory} from './operation-performance-python-saved-history.mjs';
import {assessPythonDiagnostics} from './operation-performance-python-diagnostics.mjs';

type Controls = Parameters<typeof assessPythonSqliteControls>[2];
type Profile = ReturnType<typeof pythonSqliteProfile>;
type Seeded = Awaited<ReturnType<typeof assessOriginalPythonProcesses>>;
type Stage = Parameters<typeof assessPythonDiagnostics>[0] & {python: {packageVersion?: unknown}};
type Environment = {platform?: unknown; architecture?: unknown; python?: unknown; pythonExecutableSha256?: unknown};
type Protocol = {adapter?: unknown; operation?: unknown; resultName?: unknown; fixture?: unknown; runtime?: unknown};
type Binding = Partial<Record<'cohortSha256' | 'environmentSha256' | 'historyProtocolSha256', unknown>>;
type LatencyInput = Parameters<typeof assessLatencyTarget>[0];
type InventoryInput = Parameters<typeof assessPythonWarmRunHistory>[1];
type Sample = LatencyInput['samples'][number] & InventoryInput['samples'][number] & Binding & {actualSha256?: unknown; statusRevision?: unknown};
type Series = Omit<LatencyInput, 'samples'> & Binding & {samples: readonly Sample[]};
type Diagnostics = Parameters<typeof assessPythonDiagnostics>[2];
type DiagnosticReport = Diagnostics extends ReadonlyMap<string, infer Report> ? Report : never;
type Report = Binding &
  Parameters<typeof assessPythonOriginalReceipts>[1] &
  Parameters<typeof assessPythonWarmRunHistory>[0] & DiagnosticReport & {
    sourceSha?: unknown; executionPath?: unknown; comparison?: unknown;
    observations?: readonly {seedStatusRevision?: unknown}[];
    environment?: Environment; protocol?: Protocol; runtime?: unknown; latency?: [Series];
    firstFailure?: unknown; packageFailure?: unknown; cleanup?: {failure?: unknown; closed?: unknown};
    installedPayloadsUnchanged?: unknown;
    functional?: {rows?: readonly {operation?: unknown; completed?: unknown; actualSha256?: unknown; expectedSha256?: unknown}[]};
  };
type OriginalOperation = {children?: Parameters<typeof assessPythonOriginalReceipts>[2]; stream?: Buffer};
type Originals = Record<string, OriginalOperation | undefined> & {
  savedRunHistory?: Parameters<typeof admittedPythonSavedRunHistory>[2];
  boundaryDiagnostics?: Parameters<typeof assessPythonDiagnostics>[4];
  journalRowTransport?: Parameters<typeof assessPythonJournalRowTransport>[3];
  publicSavedStream?: Parameters<typeof assessPythonSavedStream>[3];
};
type LatencyGate = Omit<ReturnType<typeof assessLatencyTarget>, 'failures' | 'missing'> & {
  failures: string[]; missing: string[];
  process?: ReturnType<typeof outcome>;
  warmProcessReceipts?: ReturnType<typeof assessPythonOriginalReceipts>;
  coldProcessReceipts?: ReturnType<typeof assessPythonOriginalReceipts>;
  warmSampleStream?: ReturnType<typeof assessPythonWarmSampleStream>;
  warmRunHistory?: ReturnType<typeof assessPythonWarmRunHistory>;
  warmDeliveryPopulation?: ReturnType<typeof assessPythonWarmDeliveryPopulation>;
  pythonSqliteControl?: ReturnType<typeof describePythonSqliteComparison>;
  pythonSqliteElapsed?: {
    median: {observedMs: number | null; diagnosticLimitMs: number};
    p95: {observedMs: number | null; diagnosticLimitMs: number};
  };
};
const bindingFields = ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const;


export function freezePythonSqliteProfile(stage: Parameters<typeof assessPythonSqliteControls>[0], platform: string, controls: Controls) {
  return pythonSqliteProfile(stage, platform, controls, assessPythonSqliteControls(stage, platform, controls));
}

export async function assessPythonReleaseMeasurements(stage: Stage, platform: string, reports: Readonly<Record<string, unknown>>,
  controls: Controls | undefined, retainedSamples: Originals = {}, sqliteProfile?: Profile, seeded: Seeded = {}) {
  requireValue(/^[a-f0-9]{40}$/u.test(stage.sourceSha ?? '') && digest(stage.python?.manifestSha256),
    'Exact Python release source and cohort required');
  const expectedEnvironment = pythonPlatformEnvironment(platform);
  requireValue(expectedEnvironment, 'Unsupported Python release platform');
  const diagnostics = controls === undefined ? {} : assessPythonSqliteControls(stage, platform, controls);
  const gates: Record<string, LatencyGate> = {};
  const publicOperations: Record<string, ReturnType<typeof outcome>> = {};
  const publicMissing: string[] = [];
  const failures: string[] = [], missing: string[] = [];
  const interpreter = stage.python.interpreterIdentity;
  if (interpreter === undefined) publicMissing.push('original installed Python interpreter identity');
  else validatePythonInterpreterIdentity(interpreter);
  missing.push(...publicMissing);
  const ownedStatus = diagnostics['warm-statusObservation'];
  if (ownedStatus && diagnostics['warm-status']?.acceptanceEligible !== true) {
    missing.push(...ownedStatus.missing.map(reason => 'warm-status: ' + reason));
  }
  if (sqliteProfile === undefined) missing.push('Python SQLite comparison profile fixed before public timing');
  else {
    requireValue(controls && isDeepStrictEqual(sqliteProfile, pythonSqliteProfile(stage, platform, controls, diagnostics)),
      'Frozen Python SQLite profile differs from original controls');
    missing.push(...sqliteProfile.missing);
  }
  const verifiedReports = new Map<string, Report>();
  let environmentSha256: unknown;
  let firstLatencyFailure: {operation: string; p95Ms: number | null; maxMs: number | null} | undefined;
  const operations = pythonReleaseOperations(stage.python.packageVersion);
  for (const name of operations) {
    const report = reports[name] as Report | undefined;
    if (!report) {
      const reason = 'original ordinary report';
      publicOperations[name] = outcome([], [reason]);
      missing.push(`${name}: ${reason}`);
      continue;
    }
    const selected = pythonOperationCase(name);
    const query = pythonCases.queries[name as keyof typeof pythonCases.queries];
    const originalFixtureSha256 = query === undefined
      ? createHash('sha256').update(pythonCases.seed.text + '\n' + JSON.stringify(pythonCases.seed.expected) + '\n').digest('hex')
      : evidenceHash({operation: name, text: selected.text,
        ...(Object.hasOwn(query,'options') ? {options: selected.options} : {}), expected: selected.expected});
    requireValue(report.sourceSha === stage.sourceSha && report.cohortSha256 === stage.python.manifestSha256 &&
      report.executionPath === 'python-sdk', 'Foreign Python ordinary release report');
    requireValue(report.environment?.platform === expectedEnvironment[0] &&
      report.environment?.architecture === expectedEnvironment[1] &&
      report.environmentSha256 === evidenceHash(report.environment) &&
      report.historyProtocolSha256 === evidenceHash(report.protocol) &&
      report.protocol?.adapter === 'python' && report.protocol?.operation === name &&
      report.protocol.fixture === selected.text && report.protocol.resultName ===
        (name.startsWith('warm-') || isSeededPythonColdOperation(name) ? selected.resultName : undefined), 'Foreign Python platform or protocol');
    requireValue(isDeepStrictEqual(report.runtime,stage.python.runtime) &&
      isDeepStrictEqual(report.protocol.runtime,stage.python.runtime), 'Foreign Python measurement runtime');
    if (interpreter !== undefined) requireValue(report.environment.python === interpreter.python &&
      report.environment.pythonExecutableSha256 === interpreter.pythonExecutableSha256,
    'Foreign installed Python measurement interpreter');
    environmentSha256 ??= report.environmentSha256;
    requireValue(report.environmentSha256 === environmentSha256, 'Mixed Python measurement environments');
    requireValue(report.latency?.length === 1 && report.latency[0].operation === name,
      'Expected exact Python operation measurements');
    const series = report.latency[0];
    requireValue(bindingFields.every(key => series[key] === report[key]),
      'Python series differs from its original report');
    requireValue(series.fixtureSha256 === originalFixtureSha256, 'Foreign Python workload identity');
    requireValue(series.samples.every(sample => sample.environmentSha256 === series.environmentSha256 &&
      sample.historyProtocolSha256 === series.historyProtocolSha256), 'Mixed Python raw sample provenance');
    verifiedReports.set(name, report);
    requireValue(report.comparison === undefined, 'Use the separately bound Python SQLite control');
    const evidence = diagnostics[name];
    const sqlite = evidence && 'summary' in evidence ? evidence : undefined;
    if (sqlite) requireValue(sqlite.environmentSha256 === report.environmentSha256 &&
      sqlite.fixtureSha256 === evidenceHash(selected) && series.load === 'isolated',
    'SQLite control and public measurement conditions differ');
    // The RC entry selects the Python policy for the authenticated operation.
    const publicLatencyLimits = pythonReleaseLatencyLimits(name);
    const operationTarget = name === 'cold-new-run' ? {samples:30,publicEndToEnd:true} : operationTargets[name];
    requireValue(operationTarget, 'Missing Python release operation target');
    const target = {...operationTarget, ...publicLatencyLimits};
    const sqliteMissing = target.comparison && !sqlite ? [`same-candidate Python SQLite control for ${name}`] : [];
    const assessed = assessLatencyTarget(series, target, [], publicLatencyLimits, true);
    const gate: LatencyGate = {...assessed, failures: [...assessed.failures], missing: [...sqliteMissing, ...assessed.missing]};
    const process = seeded[name] ?? outcome([], ['original installed Python process verification']);
    gate.process = process;
    gate.failures.push(...process.failures);
    gate.missing.push(...process.missing);
    const warm = name.startsWith('warm-');
    const retained = retainedSamples[name];
    const originals = assessPythonOriginalReceipts(name, report, retained?.children, !warm);
    gate[warm ? 'warmProcessReceipts' : 'coldProcessReceipts'] = originals;
    gate.failures.push(...originals.failures);
    gate.missing.push(...originals.missing);
    if (warm) {
      const stream = assessPythonWarmSampleStream(report, series, retained?.stream);
      gate.warmSampleStream = stream;
      gate.failures.push(...stream.failures);
      gate.missing.push(...stream.missing);
      if (name === 'warm-select' || Object.hasOwn(pythonCases.queries, name)) {
        const history = assessPythonWarmRunHistory(report, series, sqlite, [process, originals, stream]);
        gate.warmRunHistory = history;
        gate.failures.push(...history.failures);
        gate.missing.push(...history.missing);
      }
      if (name === 'warm-result') {
        const population = assessPythonWarmDeliveryPopulation(report, series, sqlite, [process, originals, stream]);
        gate.warmDeliveryPopulation = population;
        gate.failures.push(...population.failures);
        gate.missing.push(...population.missing);
      }
    }
    const {count, p95Ms, maxMs} = gate.verifiedSummary;
    const originalTiming = process.status === 'passed' && originals.status === 'passed' &&
      (!warm || gate.warmSampleStream?.status === 'passed') &&
      series.mode === 'final' && series.profiled === false && series.load === 'isolated' && !series.stoppedEarly &&
      count >= target.samples && count === gate.summary.count;
    if (sqlite) {
      const matchingStatusRevision = name !== 'warm-status' ||
        (sqlite.statusRevision === report.observations?.[0]?.seedStatusRevision &&
          series.samples.length > 0 && series.samples.every(sample => sample.statusRevision === sqlite.statusRevision));
      if (!matchingStatusRevision) gate.missing.push('matching public and SQLite status revision');
      const matchingPopulation = [gate.warmRunHistory, gate.warmDeliveryPopulation]
        .every(evidence => evidence === undefined || evidence.status === 'passed');
      let publicSummary = matchingStatusRevision && matchingPopulation ? gate.summary : undefined;
      // A fresh replay starts with one retained original. Only the first
      // verified public position can supply a diagnostic comparison.
      if (sqlite.warmStart !== undefined) {
        const firstPosition = gate.warmRunHistory?.positions?.[0];
        const firstSample = series.samples[0];
        publicSummary = firstPosition?.sqliteControlPresentAtPosition && firstSample
          ? latencySummary([firstSample], target.samples) : undefined;
      }
      gate.pythonSqliteControl = describePythonSqliteComparison(sqlite, publicSummary);
      gate.missing.push(...sqlite.missing);
      const limits = sqliteProfile?.operations[name];
      if (limits?.acceptanceEligible === true) {
        const matchedPublicSeries = originalTiming && matchingStatusRevision && matchingPopulation;
        if (!matchedPublicSeries) gate.missing.push('complete public distribution matched to the frozen SQLite control');
        else gate.pythonSqliteElapsed = {
          median: {observedMs: gate.summary.medianMs, diagnosticLimitMs: limits.medianMs},
          p95: {observedMs: gate.summary.p95Ms, diagnosticLimitMs: limits.p95Ms},
        };
      }
    }
    gate.status = outcome(gate.failures, gate.missing).status;
    gates[name] = gate;
    for (const reason of gate.failures) failures.push(`${name}: ${reason}`);
    for (const reason of gate.missing) missing.push(`${name}: ${reason}`);
    const collectionFailed = report.firstFailure || report.packageFailure || report.cleanup?.failure;
    const commonFailures: string[] = [], commonMissing: string[] = [];
    if (collectionFailed) commonFailures.push('public operation, original close or package verification failed');
    const installationVerified = report.cleanup?.closed === true && report.installedPayloadsUnchanged === true;
    if (!installationVerified) commonMissing.push('first close and installed package correspondence');
    const functional = report.functional?.rows;
    const functionalComplete = Array.isArray(functional) && functional.length === 1 &&
      functional[0].operation === name && functional[0].completed === true &&
      digest(functional[0].actualSha256) && digest(functional[0].expectedSha256);
    if (!functionalComplete) commonMissing.push('complete original functional evidence');
    const expectedSha256 = evidenceHash(selected.expected);
    const wrongResult = Array.isArray(functional) && functional.some(row => row.operation === name &&
      (digest(row.expectedSha256) && row.expectedSha256 !== expectedSha256 ||
       digest(row.actualSha256) && row.actualSha256 !== expectedSha256)) ||
      series.samples.some(sample => sample.verified === true && sample.actualSha256 !== expectedSha256);
    if (wrongResult) commonFailures.push('independent typed result oracle differs');
    failures.push(...commonFailures.map(reason => `${name}: ${reason}`));
    missing.push(...commonMissing.map(reason => `${name}: ${reason}`));
    const publicEvidence = gate.warmSampleStream ? [assessed, process, originals, gate.warmSampleStream]
      : [assessed, process, originals];
    publicOperations[name] = outcome(
      [...publicEvidence.flatMap(evidence => evidence.failures), ...commonFailures],
      [...publicEvidence.flatMap(evidence => evidence.missing), ...commonMissing]);

    if (!firstLatencyFailure && !collectionFailed && installationVerified && functionalComplete && !wrongResult &&
        originalTiming && (p95Ms !== null && p95Ms > target.p95Ms ||
          target.maxMs !== undefined && maxMs !== null && maxMs > target.maxMs)) {
      firstLatencyFailure = {operation: name, p95Ms, maxMs};
    }
  }
  const savedHistory = admittedPythonSavedRunHistory(stage, verifiedReports.get('warm-result'), retainedSamples.savedRunHistory);
  const runtime = stage.python.runtime;
  if (!digest(runtime?.moduleSha256) || !digest(runtime?.imageSha256)) {
    const reason = 'exact Python wheel Core Wasm module and platform AOT image';
    publicMissing.push(reason);
    missing.push(reason);
  }
  const publicResults = Object.entries(publicOperations);
  const publicLatency = outcome(
    publicResults.flatMap(([name, verdict]) => verdict.failures.map(reason => `${name}: ${reason}`)),
    [...publicMissing, ...publicResults.flatMap(([name, verdict]) => verdict.missing.map(reason => `${name}: ${reason}`))],
    {operations: publicOperations});
  const assessedDiagnostics = await assessPythonDiagnostics(stage, platform, verifiedReports, savedHistory, retainedSamples.boundaryDiagnostics, operations);
  const journal = assessPythonJournalRowTransport(stage, expectedEnvironment,
    verifiedReports.get('warm-result'), retainedSamples.journalRowTransport);
  const savedStream = assessPythonSavedStream(stage, expectedEnvironment,
    verifiedReports.get('warm-result'), retainedSamples.publicSavedStream);
  const chunkMissing = [...assessedDiagnostics.chunks.missing, ...savedStream.missing, ...savedStream.transport.missing];
  const chunkFailures = [...assessedDiagnostics.chunks.failures, ...savedStream.transport.failures];
  const diagnosticGates = {...assessedDiagnostics, chunks: {
    ...assessedDiagnostics.chunks, ...outcome(chunkFailures, chunkMissing),
    ...(journal === undefined ? {} : {installedJournalTransport: journal}),
    publicSavedStream: savedStream,
  }};
  for (const [name, gate] of Object.entries(diagnosticGates)) {
    failures.push(...gate.failures.map(reason => `${name}: ${reason}`));
    missing.push(...gate.missing.map(reason => `${name}: ${reason}`));
  }
  return outcome(failures, missing, {purpose: 'python-release-performance', latencyProfile: pythonReleaseLatencyProfile, sourceSha: stage.sourceSha, platform,
    cohortSha256: stage.python.manifestSha256, runtime, publicLatency, gates, diagnosticGates, pythonSqliteControls: diagnostics,
    ...(firstLatencyFailure ? {firstLatencyFailure} : {}),
    fullPerformanceAccepted: failures.length === 0 && missing.length === 0});
}

export async function runPythonReleaseAssessment(input: unknown, options: Readonly<Partial<Record<string, string>>>,
  freeze: boolean) {
  const platform = options['--platform'];
  const destination = options['--measurements'];
  const controlsPath = options['--sqlite-controls'];
  const controls = controlsPath ? await readPythonSqliteControls(controlsPath) : undefined;
  if (freeze) {
    requireValue(platform && controls && options['--output'], 'Expected original SQLite controls and an exclusive profile path');
    return freezePythonSqliteProfile(input as Stage, platform, controls);
  }
  requireValue(platform && destination, 'Python release platform and measurement directory required');
  const {reports, retainedSamples, measurementReports, diagnosticReports, sqliteProfile, profileDigest} =
    await readPythonReleaseEvidence(destination, options['--saved-run-history'],
      options['--sqlite-profile'], options['--sqlite-profile-sha256'], (input as Stage).python?.packageVersion);
  const stage = input as Stage;
  const seeded = await assessOriginalPythonProcesses(destination,stage,platform,reports);
  return {...await assessPythonReleaseMeasurements(stage, platform, reports, controls,
    retainedSamples as Originals, sqliteProfile as Profile | undefined, seeded),
    measurementReports, diagnosticReports, ...(sqliteProfile ? {sqliteProfileSha256: profileDigest} : {})};
}
