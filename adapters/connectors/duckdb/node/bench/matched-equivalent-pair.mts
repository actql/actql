// Matched provenance/timing assembly for one retained/equivalent diagnostic
// pair. Comparator equivalence is deliberately a separate admission decision.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFile} from 'node:child_process';
import {mkdir, mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {isDeepStrictEqual, promisify} from 'node:util';
import {admitEquivalentObligationPair, type RetainedCase,
  type RetainedAdmissionReport, type EquivalentAdmissionReport} from
  './equivalent-admission.mjs';
import {releaseArtifactDigest} from
  '../../../../../benchmarks/retained-results/release-artifacts.mjs';

const exec = promisify(execFile);

type Leg = 'retained-actql' | 'direct-duckdb-with-identical-obligations-and-independent-holding';
type LedgerUsage = Readonly<Record<string, string | number>>;
type Domain = typeof accountingDomains[number];
type AccountingComparison = Record<Domain, Readonly<{retained: number; equivalent: number; difference: number}>>;
type ChildReport = RetainedAdmissionReport & EquivalentAdmissionReport & {
  status?: string; executionMs?: number; warmMs?: number; cleanupMs?: number;
  accounting?: Partial<Record<Domain, number>>;
  usage?: LedgerUsage;
  retentionLedger?: LedgerUsage;
  executionLedger?: LedgerUsage;
  releasedRetentionLedger?: LedgerUsage;
  releasedExecutionLedger?: LedgerUsage;
  acquisitionEvidenceMetadata?: unknown;
  missing?: readonly string[];
};
type ChildOutput = ChildReport & {
  report?: ChildReport; revision?: string; acceptanceEligible?: boolean; nodeCompileCacheDirectory?: string;
};
type Sample = {
  status: string; report?: ChildReport; executionMs?: number; warmMs?: number; coldMs?: number; cleanupMs?: number;
  processCycleMs?: number; childRevision?: string; acceptanceEligible?: boolean; nodeCompileCacheDirectory?: string;
};
type ChildRunner = (label: Leg, args: string[], timeoutMs: number, script: string,
  environment: NodeJS.ProcessEnv) => Promise<Sample>;
type PairFixture = {
  id: string; workload: string; layout: string; rows: number; createSourceSql: string;
  limits: {timeoutMs: number; cleanupTimeoutMs: number}; program: () => unknown;
} & Partial<Pick<RetainedCase, 'cardinalities' | 'identity'>>;
type PairOptions = {
  fixture: PairFixture; checkout: string; database: string; directory: string; index: number;
  estimateProfileDirectory?: string; runChild?: ChildRunner;
  inspectCheckout?: typeof defaultInspectCheckout;
  inspectReleaseArtifacts?: typeof releaseArtifactDigest;
};

const sha256 = (value: string | Uint8Array) =>
  createHash('sha256').update(value).digest('hex');

async function fileHash(path: string) {
  return sha256(await readFile(path));
}

type ChildFailure = Error & {stdout?: string; stderr?: string; code?: string | number; signal?: string; killed?: boolean};

function childFailure(cause: unknown, cycleMs: number) {
  const error = cause as ChildFailure;
  let report: ChildReport | undefined;
  try {
    if (error.stdout !== undefined) report = JSON.parse(error.stdout);
  } catch {}
  return Object.freeze({
    status: 'failed',
    processCycleMs: cycleMs,
    report,
    error: Object.freeze({
      name: error.name,
      message: error.message,
      code: error.code,
      signal: error.signal,
      killed: error.killed,
      stderr: error.stderr,
    }),
  });
}

function normalize(label: Leg, value: ChildOutput, cycleMs: number): Sample {
  const report = label === 'retained-actql' ? value.report : value;
  const completedStatus = label === 'retained-actql' ? 'completed' : 'diagnostic-completed';
  const completed = report?.status === completedStatus;
  const cleanupMs = report?.cleanupMs;
  let coldMs: number | undefined;
  if (completed) {
    assert(typeof cleanupMs === 'number' && Number.isFinite(cleanupMs) && cleanupMs >= 0,
      'CompletedChildWithoutCleanupTiming');
    assert(typeof report?.executionMs === 'number' && Number.isFinite(report.executionMs) &&
      report.executionMs >= 0, 'CompletedChildWithoutExecutionTiming');
    assert(typeof report.warmMs === 'number' && Number.isFinite(report.warmMs) &&
      report.warmMs >= 0, 'CompletedChildWithoutWarmTiming');
    // The parent cycle covers the same fresh-child boundary for both legs.
    // Subtract only the separately measured cleanup interval; never add the
    // overlapping child execution interval to it.
    coldMs = cycleMs - cleanupMs;
    assert(coldMs >= 0, 'InvalidColdTimingBoundary');
  }
  return Object.freeze({
    status: completed ? completedStatus : value.status ?? 'failed',
    executionMs: report?.executionMs,
    warmMs: report?.warmMs,
    coldMs,
    cleanupMs,
    processCycleMs: cycleMs,
    childRevision: value.revision,
    acceptanceEligible: value.acceptanceEligible === true,
    nodeCompileCacheDirectory: value.nodeCompileCacheDirectory,
    report,
  });
}

const accountingDomains = Object.freeze([
  'nativeSemanticRows',
  'nativeSemanticCells',
  'nativeSemanticBytes',
  'jsMaterializedCells',
  'identityPasses',
  'identityPreimageBytes',
  'retainedStoreBytes',
  'measuredGuardWork',
  'measuredGuardBytes',
  'measuredGuardNodes',
  'reusedGuardWork',
  'reusedGuardBytes',
  'reusedGuardNodes',
  'logicalGuardWork',
  'logicalGuardBytes',
  'logicalGuardNodes',
  'comparisonWork',
  'comparisonBytes',
  'comparisonNodes',
] as const);

const exactLogicalDomains = Object.freeze([
  'logicalGuardWork',
  'logicalGuardBytes',
  'logicalGuardNodes',
  'comparisonWork',
  'comparisonBytes',
  'comparisonNodes',
] as const);

function compareAccounting(retained: Sample, equivalent: Sample): Readonly<AccountingComparison> {
  const product = retained.report?.accounting;
  const direct = equivalent.report?.accounting;
  assert(product && direct, 'CompletedPairWithoutAccounting');
  return Object.freeze(Object.fromEntries(accountingDomains.map(key => {
    const retained = product[key], equivalent = direct[key];
    assert(typeof retained === 'number' && Number.isSafeInteger(retained) && retained >= 0 &&
      typeof equivalent === 'number' && Number.isSafeInteger(equivalent) && equivalent >= 0,
    `InvalidAccountingDomain:${key}`);
    return [key, Object.freeze({retained, equivalent, difference: retained - equivalent})];
  })) as AccountingComparison);
}

const usageInteger = (value: unknown, label: string) => {
  const number = typeof value === 'string' && /^(0|[1-9][0-9]*)$/.test(value)
    ? BigInt(value) : typeof value === 'number' && Number.isSafeInteger(value) &&
      value >= 0 ? BigInt(value) : undefined;
  assert(number !== undefined, `InvalidResourceUsage:${label}`);
  return number;
};

const terminalUsage = (usage: LedgerUsage, label: string) => {
  const unresolved = [
    'uncertain_transfer_bytes',
    'reserved_transfer_bytes',
    'held_bytes',
    'reserved_retention_bytes',
    'reserved_execution_bytes',
  ];
  for (const key of unresolved) {
    assert.equal(usageInteger(usage[key], `${label}.${key}`), 0n,
      `UnsettledResourceUsage:${label}.${key}`);
  }
};

function compareTransferWork(retained: Sample, equivalent: Sample, accounting: Readonly<AccountingComparison>) {
  const product = retained.report?.usage;
  const directRetention = equivalent.report?.retentionLedger;
  const directExecution = equivalent.report?.executionLedger;
  const releasedRetention = equivalent.report?.releasedRetentionLedger;
  const releasedExecution = equivalent.report?.releasedExecutionLedger;
  assert(product && directRetention && directExecution && releasedRetention &&
    releasedExecution, 'CompletedPairWithoutResourceAccounting');
  terminalUsage(product, 'retained');
  terminalUsage(releasedRetention, 'equivalent.releasedRetention');
  terminalUsage(releasedExecution, 'equivalent.releasedExecution');
  for (const [label, usage] of [
    ['equivalent.retention', directRetention],
    ['equivalent.execution', directExecution],
  ] as const) {
    for (const key of ['planning_work', 'attempts', 'transferred_bytes']) {
      usageInteger(usage[key], `${label}.${key}`);
    }
  }
  const productAttempts = usageInteger(product.attempts,
    'retained.attempts');
  const directAttempts = usageInteger(directRetention.attempts,
    'equivalent.retention.attempts') + usageInteger(directExecution.attempts,
    'equivalent.execution.attempts');
  // These are physical ledger admissions, not semantic task occurrences.
  // Different valid holding/transfer implementations may use different counts.
  // Exact acquisition, Compute, consumer and release obligations are admitted
  // separately; requiring equal physical attempts would add artificial work.
  const directControlTransfer = usageInteger(
    directRetention.transferred_bytes,
    'equivalent.retention.transferred_bytes',
  ) + usageInteger(
    directExecution.transferred_bytes,
    'equivalent.execution.transferred_bytes',
  );
  // The independent assembly has no child control channel. Native-to-semantic
  // bytes remain visible in the physical accounting comparison instead.
  assert.equal(directControlTransfer, 0n,
    'IndependentControlTransferMustRemainSeparate');
  const logical = Object.freeze({
    retainedWork: accounting.logicalGuardWork.retained +
      accounting.comparisonWork.retained,
    equivalentWork: accounting.logicalGuardWork.equivalent +
      accounting.comparisonWork.equivalent,
    retainedBytes: accounting.logicalGuardBytes.retained +
      accounting.comparisonBytes.retained,
    equivalentBytes: accounting.logicalGuardBytes.equivalent +
      accounting.comparisonBytes.equivalent,
    retainedNodes: accounting.logicalGuardNodes.retained +
      accounting.comparisonNodes.retained,
    equivalentNodes: accounting.logicalGuardNodes.equivalent +
      accounting.comparisonNodes.equivalent,
  });
  assert.equal(logical.retainedWork, logical.equivalentWork);
  assert.equal(logical.retainedBytes, logical.equivalentBytes);
  assert.equal(logical.retainedNodes, logical.equivalentNodes);
  return Object.freeze({
    logical,
    attempts: Object.freeze({
      retained: Number(productAttempts),
      equivalent: Number(directAttempts),
    }),
    physical: Object.freeze({
      retainedPlanningWork: Number(usageInteger(product.planning_work,
        'retained.planning_work')),
      equivalentPlanningWork: Number(usageInteger(
        directRetention.planning_work,
        'equivalent.retention.planning_work',
      ) + usageInteger(
        directExecution.planning_work,
        'equivalent.execution.planning_work',
      )),
      retainedControlTransferBytes: product.transferred_bytes,
      equivalentControlTransferBytes: directControlTransfer.toString(),
      retainedSemanticTransferBytes:
        accounting.nativeSemanticBytes.retained,
      equivalentSemanticTransferBytes:
        accounting.nativeSemanticBytes.equivalent,
      scope: 'logical work is equal; physical attempts, planner, control-channel, and semantic transfer are observed separately',
    }),
    terminalReleaseConfirmed: true,
  });
}

const defaultRunChild: ChildRunner = async (label, arguments_, timeoutMs, script, environment) => {
  const started = performance.now();
  try {
    const result = await exec(process.execPath, [script, ...arguments_], {
      timeout: timeoutMs,
      maxBuffer: 16 * 1024 * 1024,
      env: environment,
    });
    const cycleMs = performance.now() - started;
    return normalize(label, JSON.parse(result.stdout), cycleMs);
  } catch (error) {
    return childFailure(error, performance.now() - started);
  }
};

async function defaultInspectCheckout(checkout: string) {
  const git = async (arguments_: string[]) => (await exec('git', arguments_, {
    cwd: checkout,
  })).stdout.trim();
  return Object.freeze({
    revision: await git(['rev-parse', 'HEAD']),
    dirty: Boolean(await git(['status', '--porcelain'])),
  });
}

export async function runMatchedEquivalentPair({
  fixture,
  checkout,
  database,
  directory,
  index,
  estimateProfileDirectory,
  runChild = defaultRunChild,
  inspectCheckout = defaultInspectCheckout,
  inspectReleaseArtifacts = releaseArtifactDigest,
}: PairOptions) {
  if (!fixture || typeof checkout !== 'string' || !checkout.length ||
      typeof database !== 'string' || !database.length ||
      typeof directory !== 'string' || !directory.length ||
      !Number.isSafeInteger(index) || index < 0 ||
      (estimateProfileDirectory !== undefined &&
        (typeof estimateProfileDirectory !== 'string' || !estimateProfileDirectory.length)) ||
      typeof runChild !== 'function' || typeof inspectCheckout !== 'function' ||
      typeof inspectReleaseArtifacts !== 'function') {
    throw new TypeError('InvalidMatchedPairArguments');
  }
  const initialCheckout = await inspectCheckout(checkout);
  if (!initialCheckout || typeof initialCheckout.revision !== 'string' ||
      !initialCheckout.revision.length ||
      typeof initialCheckout.dirty !== 'boolean') {
    throw new TypeError('InvalidCheckoutInspection');
  }
  const revision = initialCheckout.revision;
  if (initialCheckout.dirty) {
    throw new Error('MatchedPairRequiresCleanCheckout');
  }
  const artifactDigest = await inspectReleaseArtifacts(checkout);
  if (!/^[0-9a-f]{64}$/.test(artifactDigest)) {
    throw new Error('InvalidReleaseArtifactDigest');
  }
  const registration = await readFile(join(
    checkout,
    'benchmarks/retained-results/experiment.json',
  ));
  const sourceContentHash = await fileHash(database);
  const first = index % 2 === 0
    ? 'direct-duckdb-with-identical-obligations-and-independent-holding'
    : 'retained-actql';
  const second = first === 'retained-actql'
    ? 'direct-duckdb-with-identical-obligations-and-independent-holding'
    : 'retained-actql';
  const order: readonly Leg[] = Object.freeze([first, second] as const);
  const samples: Partial<Record<Leg, Sample>> = {};
  const timeoutMs = fixture.limits.timeoutMs +
    fixture.limits.cleanupTimeoutMs;
  // A fresh process can still read V8 code compiled by an earlier process.
  // Give each leg an empty, private cache for this pair and remove it after
  // both children exit. No previous diagnostic can silently warm either leg.
  const cacheRoot = await mkdtemp(join(directory, 'node-cache-pair-'));
  try {
    for (const label of order) {
      const cacheDirectory = join(cacheRoot, label);
      await mkdir(cacheDirectory);
      assert.equal((await readdir(cacheDirectory)).length, 0,
        'MatchedPairCompileCacheNotFresh');
      const environment: NodeJS.ProcessEnv = {...process.env,
        NODE_COMPILE_CACHE: cacheDirectory};
      delete environment.NODE_DISABLE_COMPILE_CACHE;
      const script = join(
        checkout,
        'adapters/connectors/duckdb/node/bench',
        label === 'retained-actql'
          ? 'retained-case.mjs'
          : 'equivalent-case.mjs',
      );
      const arguments_ = label === 'retained-actql'
        ? [checkout, database, directory, fixture.workload, fixture.layout,
          String(fixture.rows), '1',
          ...(estimateProfileDirectory === undefined ? [] : [estimateProfileDirectory])]
        : [database, directory, fixture.workload, fixture.layout,
          String(fixture.rows)];
      const sample = await runChild(label, arguments_, timeoutMs, script, environment);
      samples[label] = sample;
      if (runChild === defaultRunChild && sample.status !== 'failed' &&
          !sample.nodeCompileCacheDirectory?.startsWith(
            cacheDirectory + '/',
          )) {
        throw new Error('MatchedPairCompileCacheUnverified');
      }
      if (await fileHash(database) !== sourceContentHash) {
        throw new Error('MatchedPairSourceChanged');
      }
      const currentCheckout = await inspectCheckout(checkout);
      if (currentCheckout.revision !== revision || currentCheckout.dirty) {
        throw new Error('MatchedPairSourcesChanged');
      }
      if (await inspectReleaseArtifacts(checkout) !== artifactDigest) {
        throw new Error('MatchedPairReleaseArtifactsChanged');
      }
    }
  } finally {
    await rm(cacheRoot, {recursive: true, force: true});
  }
  const equivalent = samples[
    'direct-duckdb-with-identical-obligations-and-independent-holding'
  ];
  const retained = samples['retained-actql'];
  assert(retained && equivalent, 'MissingMatchedPairLeg');
  const completed = equivalent.status === 'diagnostic-completed' &&
    retained.status === 'completed';
  const accountingComparison = completed
    ? compareAccounting(retained, equivalent)
    : undefined;
  const logicalAccountingEquivalent = accountingComparison !== undefined && exactLogicalDomains.every(
    key => accountingComparison[key].difference === 0,
  );
  const acquisitionMetadataEquivalent = completed && isDeepStrictEqual(
    retained.report?.acquisitionEvidenceMetadata,
    equivalent.report?.acquisitionEvidenceMetadata,
  );
  const transferWorkComparison = accountingComparison && logicalAccountingEquivalent &&
    acquisitionMetadataEquivalent
    ? compareTransferWork(retained, equivalent, accountingComparison)
    : undefined;
  const transferWorkAccountingEquivalent = Boolean(transferWorkComparison);
  const closed = Object.freeze([
    'matched process/cold timing boundaries',
    'matched warm timing boundary',
    'finite expression-demand and negative conformance',
    ...(acquisitionMetadataEquivalent
      ? ['acquisition evidence metadata parity'] : []),
    ...(transferWorkAccountingEquivalent
      ? ['transfer and logical-work accounting equivalence'] : []),
  ]);
  const closedSet = new Set(closed);
  const unresolved = [...new Set([
    ...(equivalent.report?.missing ?? []).filter(value =>
      !closedSet.has(value)),
    ...(!logicalAccountingEquivalent
      ? ['logical guard and comparison charge parity'] : []),
    ...(!acquisitionMetadataEquivalent
      ? ['acquisition evidence metadata parity'] : []),
    ...(!transferWorkAccountingEquivalent
      ? ['transfer/work accounting equivalence'] : []),
  ])];
  let equivalentObligationAdmission;
  if (completed && unresolved.length === 0) {
    const {id, workload, cardinalities, identity} = fixture;
    assert(cardinalities && identity, 'MissingEquivalentAdmissionFixture');
    equivalentObligationAdmission = admitEquivalentObligationPair({
      fixture: {id, workload, cardinalities, identity},
      retained,
      equivalent,
      logicalAccountingEquivalent,
      acquisitionMetadataEquivalent,
      transferWorkAccountingEquivalent,
      unresolved,
    });
  }
  return Object.freeze({
    index,
    caseId: fixture.id,
    order,
    samples: Object.freeze(samples),
    provenance: Object.freeze({
      revision,
      releaseArtifactSha256: artifactDigest,
      registrationSha256: sha256(registration),
      sourceContentSha256: sourceContentHash,
      sourceDefinitionSha256: sha256(fixture.createSourceSql),
      programSha256: sha256(JSON.stringify(fixture.program())),
      runtime: process.version,
      nodeOptions: process.env.NODE_OPTIONS ?? '',
      nodeCompileCache: 'empty private cache for each leg of each pair',
      initialPlacement: 'one immutable fixture database; no resident copy',
      processBoundary: 'fresh child per leg',
      coldBoundary: 'parent spawn through child exit minus child cleanup',
      executionBoundary: 'leg-owned setup through completed holdings',
      cleanupBoundary: 'leg-owned confirmed release interval',
    }),
    status: completed && logicalAccountingEquivalent &&
      acquisitionMetadataEquivalent && transferWorkAccountingEquivalent
      ? 'diagnostic-completed' : 'failed',
    accountingComparison,
    logicalAccountingEquivalent,
    acquisitionMetadataEquivalent,
    transferWorkAccountingEquivalent,
    transferWorkComparison,
    equivalentObligationAdmission,
    acceptanceEligible: equivalentObligationAdmission?.accepted === true,
    closed,
    missing: Object.freeze([
      ...unresolved,
      ...(equivalentObligationAdmission ? []
        : ['equivalent-obligation admission']),
    ]),
  });
}
