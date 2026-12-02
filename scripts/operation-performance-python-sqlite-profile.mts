import {operationTargets} from './operation-performance.mjs';
import {pythonWarmOperations} from './operation-performance-python-input.mjs';
import {digest, evidenceHash, outcome, requireValue, sqliteLatencyLimits} from './operation-performance-sample-summary.mjs';
import type {latencySummary} from './operation-performance-sample-summary.mjs';
import type {verifyPythonCancellationPhases} from './python-performance-artifact.mjs';

type Summary = ReturnType<typeof latencySummary>;
type Environment = {platform?: unknown; architecture?: unknown; python?: unknown; pythonExecutableSha256?: unknown};
type Interpreter = {python: string; pythonExecutableSha256: string};
type Stage = {sourceSha?: unknown; python?: {manifestSha256?: unknown; interpreterIdentity?: unknown}};
export type PythonSqliteComparison = {summary: Summary; observationSha256: string; fixtureSha256: string; environmentSha256: string;
  receiptSha256?: string; policy?: {receiptSha256: string}; connectionConditions: unknown; acceptanceEligible: boolean;
  cancellation?: ReturnType<typeof verifyPythonCancellationPhases>; missing: readonly string[]};
type ControlFiles = Readonly<Record<string, {observationSha256?: unknown; receiptSha256?: unknown}>>;
type FrozenControl = ControlFiles[string] & {policyReceiptSha256?: string; statusCancellation?: PythonSqliteComparison['cancellation']};
type Controls = Readonly<{files?: ControlFiles}>;
const platforms = Object.freeze({'linux-x64': ['linux', 'x86_64'], 'darwin-arm64': ['darwin', 'arm64']} as const);
type Platform = keyof typeof platforms;

export function pythonPlatformEnvironment(platform: string) {
  return Object.hasOwn(platforms, platform) ? platforms[platform as Platform] : undefined;
}

export function validatePythonInterpreterIdentity(input: unknown): asserts input is Interpreter {
  const identity = input as Partial<Interpreter> | null | undefined;
  requireValue(typeof identity?.python === 'string' && /^\d+\.\d+\.\d+$/u.test(identity.python) &&
    digest(identity.pythonExecutableSha256), 'Invalid installed Python interpreter identity');
}

export function bindPythonSqliteEnvironment(stage: Stage, platform: string, value: unknown) {
  const expected = pythonPlatformEnvironment(platform);
  const environment = value as Environment | null | undefined;
  requireValue(expected && environment?.platform === expected[0] && environment.architecture === expected[1] &&
    digest(environment.pythonExecutableSha256), 'Foreign Python SQLite control platform');
  const interpreter = stage.python?.interpreterIdentity;
  if (interpreter !== undefined) {
    validatePythonInterpreterIdentity(interpreter);
    requireValue(environment.python === interpreter.python && environment.pythonExecutableSha256 === interpreter.pythonExecutableSha256,
      'Foreign installed Python SQLite control interpreter');
  }
  return evidenceHash(environment);
}

export function describePythonSqliteComparison<Control extends PythonSqliteComparison>(control: Control, publicSummary?: Summary) {
  const diagnosticProfile = sqliteLatencyLimits(control.summary);
  const publicComparison = publicSummary === undefined ? {} : {
    publicSampleCount: publicSummary.count,
    publicRelativeToPhysicalControl: Object.fromEntries((['medianMs', 'p95Ms'] as const).map(key => {
      const publicMs = publicSummary[key], sqliteMs = control.summary[key];
      requireValue(sqliteMs !== null, 'Complete SQLite baseline distribution required');
      return [key, {publicMs, sqliteMs,
        ratio: publicMs === null || sqliteMs === 0 ? null : publicMs / sqliteMs,
        deltaMs: publicMs === null ? null : publicMs - sqliteMs}];
    })),
  };
  return {...control, diagnosticProfile, ...publicComparison};
}

type OperationProfile = ReturnType<typeof sqliteLatencyLimits> &
  Pick<PythonSqliteComparison, 'observationSha256' | 'fixtureSha256' | 'environmentSha256' | 'connectionConditions' | 'acceptanceEligible'>;

export function pythonSqliteProfile(stage: Stage, platform: string, controls: Controls,
  comparisons: Readonly<Record<string, PythonSqliteComparison |
    {observationSha256: string; acceptanceEligible: false} | undefined>>) {
  requireValue(typeof stage.sourceSha === 'string' && /^[a-f0-9]{40}$/u.test(stage.sourceSha) &&
    digest(stage.python?.manifestSha256) && pythonPlatformEnvironment(platform),
  'Exact Python profile source, wheel and platform required');
  const operations: Record<string, OperationProfile> = {};
  const controlFiles: Record<string, FrozenControl> = {...controls.files};
  const missing: string[] = [];
  let environmentSha256: string | undefined;
  for (const operation of pythonWarmOperations.filter(name => operationTargets[name]?.comparison)) {
    const comparator = comparisons[operation];
    if (!comparator || !('summary' in comparator)) {
      missing.push(`${operation}: same-candidate Python SQLite control`);
      continue;
    }
    environmentSha256 ??= comparator.environmentSha256;
    requireValue(comparator.environmentSha256 === environmentSha256, 'Mixed Python SQLite control environments');
    const files = controls.files?.[operation];
    const retained = files?.observationSha256 === comparator.observationSha256 && digest(files.receiptSha256) &&
      (comparator.receiptSha256 === undefined ? !comparator.acceptanceEligible : files.receiptSha256 === comparator.receiptSha256);
    if (!retained) {
      missing.push(`${operation}: original SQLite observation and control receipt bytes`);
    }
    const requiresPolicy = operation === 'warm-status' || operation === 'warm-result';
    const policyReceiptSha256 = comparator.policy?.receiptSha256;
    const hasPolicy = typeof policyReceiptSha256 === 'string' && digest(policyReceiptSha256);
    const statusCancellation = operation === 'warm-status' ? comparator.cancellation : undefined;
    const cancellationRetained = operation !== 'warm-status' || statusCancellation !== undefined;
    if (requiresPolicy && hasPolicy && files) {
      controlFiles[operation] = {...files, policyReceiptSha256,
        ...(statusCancellation === undefined ? {} : {statusCancellation})};
    } else if (requiresPolicy && !hasPolicy && comparator.acceptanceEligible) {
      missing.push(`${operation}: original Account policy control receipt`);
    }
    if (!cancellationRetained && comparator.acceptanceEligible) {
      missing.push(`${operation}: original cancellation phase receipts`);
    }
    const {diagnosticProfile} = describePythonSqliteComparison(comparator);
    operations[operation] = {observationSha256: comparator.observationSha256, fixtureSha256: comparator.fixtureSha256,
      environmentSha256: comparator.environmentSha256, connectionConditions: comparator.connectionConditions,
      ...diagnosticProfile, acceptanceEligible: retained && (!requiresPolicy || hasPolicy) && cancellationRetained &&
        comparator.acceptanceEligible && comparator.missing.length === 0};
    if (comparator.acceptanceEligible !== true && comparator.missing.length === 0) {
      missing.push(`${operation}: matched indispensable durable work`);
    }
    missing.push(...comparator.missing.map(reason => `${operation}: ${reason}`));
  }
  return outcome([], missing, {purpose: 'python-sqlite-comparison-profile', sourceSha: stage.sourceSha,
    cohortSha256: stage.python?.manifestSha256, platform, controlsSha256: evidenceHash(controls),
    controlFiles, operations});
}
