import type {PublicLatencySample, latencySummary, resourceSummary} from './operation-performance-sample-summary.mjs';

export {publicLatencyTarget, assessPublicLatencySamples} from './operation-performance-sample-summary.mjs';

type SqliteSettings = {
  sqliteVersion: string;
  journal_mode: string;
  synchronous: number;
  fullfsync: number;
  checkpoint_fullfsync: number;
  locking_mode?: string;
  wal_autocheckpoint?: number;
  journal_size_limit?: number;
};
type SynchronizationDifference = {setting: string; observed: number; comparator: number; reason: string};
type SynchronizationComparison = {matched: boolean; equivalentDifferences: SynchronizationDifference[]};
type SqliteComparisonEntry = {
  operation: string;
  mode: string;
  fixtureSha256: string;
  expectedSha256: string;
  conditions: {durability: string; parameters: readonly unknown[]};
  essentialOverhead: {medianMs: number; p95Ms: number};
  noiseMs: number;
  medianMs: number;
  p95Ms: number;
};
type StorageConditions = {settings: SqliteSettings; materialization?: object; bodyBytes: Record<string, number>};
type StorageComparison = {summary: ReturnType<typeof latencySummary>;
  noiseMs: number; diagnosticLimits: {medianMs: number; p95Ms: number};
  coverage: string; qualification: string; conditions: StorageConditions;
  synchronizationComparison?: SynchronizationComparison};
type SqliteComparisonProfile = {entries: SqliteComparisonEntry[]; settings: SqliteSettings;
  environmentSha256: string; qualification: string; resultStorage?: StorageComparison};
export function calibrateSqliteComparisonProfile(baseline: unknown, resultControl: object):
  SqliteComparisonProfile & {resultStorage: StorageComparison};
export function calibrateSqliteComparisonProfile(baseline: unknown, resultControl?: unknown):
  SqliteComparisonProfile;

type Gate = {status: string; failures: readonly string[]; missing: readonly string[]};
type Limiting = {p95Ms: number; maxMs: number};
type OperationTarget = {samples: number; p95Ms?: number; maxMs?: number; medianMs?: number;
  publicEndToEnd?: boolean; comparison?: string;
  synchronizationComparison?: SynchronizationComparison;
  resultStorageSynchronizationComparison?: SynchronizationComparison;};
type Sample = PublicLatencySample & {cohortSha256: string; fixtureSha256: string;
  pid?: number; hostId?: string; stateId?: string};
type LatencySeries = {operation: string; mode: string; cohortSha256: string; fixtureSha256: string;
  environmentSha256: string; samples: readonly Sample[]; profiled?: boolean; load?: string; stoppedEarly?: boolean};
type OperationCounters = {id: string; operation: string} & Readonly<Record<string, unknown>>;
type History = {size: number; operation?: string; fixtureSha256?: string; supported?: boolean; reason?: string}
  & Readonly<Record<string, unknown>>;
type Chunk = {bytes: number} & Readonly<Record<string, unknown>>;
type Boundary = {case: string} & Readonly<Record<string, unknown>>;

export const operationTargets: Readonly<Record<string, OperationTarget>>;
export const historySizes: readonly number[];
export function assessLatencyTarget(series: LatencySeries, target: OperationTarget,
  initialMissing?: readonly string[], publicLimits?: Limiting, allowAdditionalSamples?: boolean): Gate & {
    operation: string; target: OperationTarget; summary: ReturnType<typeof latencySummary>;
    verifiedSummary: ReturnType<typeof latencySummary>; resources: ReturnType<typeof resourceSummary>;
    resultStorage: Record<'medianMs' | 'p95Ms', {publicMs: number | null; storageControlMs: number;
      ratio: number | null; deltaMs: number | null; diagnosticLimitMs: number; publicAcceptance: 'unmatched'}> | null;
  };
export function assessStructure(report: {operations?: readonly OperationCounters[]; frames?: unknown},
  allowPythonColdNewRun?: boolean): Gate & {operationCount?: number; operations?: unknown};
export function assessHistory(rows: readonly History[]): Gate;
export function assessHistoryOperations(rows: readonly History[], requiredOperations: readonly string[]): Gate;
export function assessChunks(rows: readonly Chunk[]): Gate;
export function assessBoundaries(rows: readonly Boundary[]): Gate;


type NativeDiagnosticSummary = {count: number; minMs: number; medianMs: number; maxMs: number;
  p95Ms: null; medianMethod: 'upper-middle order statistic'};
type NativeDiagnosticOperation = {total: NativeDiagnosticSummary; sqliteProcess: NativeDiagnosticSummary;
  conversionAndOracle: NativeDiagnosticSummary; launcherAndRemaining: NativeDiagnosticSummary};
type NativeDiagnostic = Gate & {operations: Readonly<Record<'select' | 'savedRow', NativeDiagnosticOperation>>;
  unmeasuredCounters: Readonly<Record<string, null>>; comparisonProfile: null; essentialOverheadAllowance: null};
type AssessmentInput = {sourceSha: string; cohortSha256: string; environmentSha256: string; historyProtocolSha256: string;
  comparison?: {nativeSqliteDiagnostic?: {control: unknown; protocolText: string}; [field: string]: unknown};
  [section: string]: unknown};

export function assessNativeSqliteDiagnostic(control: unknown, protocolText: string): NativeDiagnostic;
export function assessPerformanceEvidence(report: AssessmentInput): Gate & {
  diagnostics?: {nativeSqlite: NativeDiagnostic};
};

type PriorityOperation = 'warm-select' | 'warm-result';
type PriorityCheck = {checks: Partial<Record<`${PriorityOperation} latency`, Pick<ReturnType<typeof assessLatencyTarget>, 'summary'>> &
  Record<`${PriorityOperation} workload`, {status: string; firstQueryMs?: number | null}>>};
type PriorityTransitionInput = {sourceSha: string;
  platforms?: Partial<Record<'node' | 'python', readonly AssessmentInput[]>>; collectorAttempt?: unknown};
export const priorityTransitionTarget: Readonly<{samples: 100; medianMs: 250; p95Ms: 500}>;
export function assessPriorityTransition(input: PriorityTransitionInput, ordinaryOriginalsVerified?: boolean): Gate & {
  purpose: 'priority-transition-only'; target: typeof priorityTransitionTarget;
  gates: Partial<Record<'node' | 'python', Gate & PriorityCheck>>;
  releaseAccepted: false; fullPerformanceAccepted: false;
};

type LatencyComparison = {operation: string; environmentSha256: string; fixtureSha256: string;
  executableSha256?: string; load?: string; expectedSha256?: string;
  comparisonMatch?: unknown; comparisonSettings?: unknown; resultStorageMatch?: unknown};
export function calibratedLatencyTarget(series: LatencyComparison, comparison?: unknown):
  {target: OperationTarget; missing: string[]};
export function assessLatency(series: LatencySeries, comparison?: unknown): ReturnType<typeof assessLatencyTarget>;
export function assessPythonOrdinaryLatency(series: LatencySeries, comparison?: unknown): ReturnType<typeof assessLatencyTarget>;
export function assessNativeOperations(report: unknown): Gate & {purpose: string};
export function recordOperationMeasurements(series: LatencySeries): ReturnType<typeof latencySummary> & {
  operation: string; mode: 'record-only'; resources: ReturnType<typeof resourceSummary>; acceptanceAssessed: false;
};
export function collectOperationSamples<Identity extends {cohortSha256: string; fixtureSha256: string}>(
  input: {operation: string; mode: 'diagnostic' | 'final' | 'record-only'; identity: Identity; stateId: string;
    execute(iteration: number): unknown; emit(row: Sample & Identity): unknown; targetP95Ms?: number;
    now?(): bigint; cpu?(): NodeJS.CpuUsage; pid?: number},
): Promise<{samples: (Sample & Identity)[]; stoppedEarly: boolean; stopReason: string | null}>;
