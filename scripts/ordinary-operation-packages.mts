// Reuse the existing normal Client artifact. This consumer never packs,
// compiles, publishes or substitutes source packages for a missing artifact.
import assert from 'node:assert/strict';
import {createHash, type BinaryLike, type BinaryToTextEncoding} from 'node:crypto';
import {execFile, execFileSync} from 'node:child_process';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, cpus, platform, release, totalmem} from 'node:os';
import {basename, join, resolve} from 'node:path';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {CLIENT_PACKAGES, checkoutState} from './packed-client-packages.mjs';
import {inventory} from './package-release.mjs';
import {verifyPackedOrdinaryNodePackages} from './ordinary-packed-client.mjs';
import {nodeOperationProtocol, nodePriorityProtocol, nodeWarmSmallQueryFixtures} from './benchmark-node-operations.mjs';
import {calibrateSqliteComparisonProfile} from './operation-performance.mjs';

type Adapter = 'node' | 'native' | 'python';
type ExactId = string | number;
type RepoIdentity = {id: number; full_name: string};
type PullRequest = {
  number: number; url: string; head: {sha: string; ref: string; repo: RepoIdentity};
  base: {sha: string; ref: string; repo: RepoIdentity};
};
type Run = {
  id: number; repository: RepoIdentity; event: string; head_sha: string; head_commit: {id: string};
  head_branch: string; path: string; status: string; conclusion: string | null; run_attempt: number;
  pull_requests: PullRequest[]; referenced_workflows: {sha: string; ref: string; path: string}[];
};
type Artifact = {
  id: number; digest: string; expired: boolean; name: string;
  workflow_run: {repository_id: number; head_repository_id: number; id: number; head_sha: string};
};
type Job = {
  name: string; status: string; conclusion: string; id: number; head_sha: string;
  run_id: number; run_attempt: number; steps?: {name: string; status: string; conclusion: string}[];
};
type Commit = {sha: string; tree: {sha: string}; parents: {sha: string}[];
  verification?: {verified: boolean; reason: string}};
type Ancestry = {html_url: string; status: string; behind_by: number; ahead_by: number;
  base_commit: Commit; merge_base_commit: Commit; total_commits: number; commits: Commit[]};
type OriginalWorkflow = {runId?: string; runAttempt?: string; sourceSha?: string; ref?: string;
  event: {repository: RepoIdentity; number: number; pull_request: PullRequest}};
type Selection = {repository: string; sourceSha: string; runId: ExactId; artifactId: ExactId};
type ProducerMetadata = Selection & {artifact: Artifact; run: Run; jobs: Job[];
  buildSourceSha?: string; adapter?: Adapter; producerJob?: string; nativeApproval?: boolean};
type BuildInputs = ProducerMetadata & {manifest: {sourceSha: string}; manifestSha256: string;
  headCommit: Commit; sourceCommit: Commit; originalWorkflow?: OriginalWorkflow;
  diagnosticHeadComparison?: Ancestry;
  baseAdvanceComparisons?: {eventBaseToActualBase: Ancestry; actualBaseToHead?: Ancestry}};
type Platform = 'linux-x64' | 'darwin-arm64';
type WheelSelection = {runId: string; attempt: string} & Record<Platform, {artifactId: string; producerJob: string}>;
type Inspection = Selection & {token?: string; adapter?: Adapter; producerJob?: string;
  nativeApproval?: boolean; packages?: string; nativePackages?: string; diagnosticArchive?: string;
  originalWorkflow?: OriginalWorkflow; ordinaryPythonWheel?: {platform: Platform; attempt: string}};
type MetadataFetcher = (url: string, init: RequestInit) => Promise<{ok: boolean; status: number; text(): Promise<string>}>;
type FixedComparison = {baseline: Parameters<typeof calibrateSqliteComparisonProfile>[0] &
  {environment: unknown; load: string}; resultControl?: unknown;
  profile: ReturnType<typeof calibrateSqliteComparisonProfile>};
type ProducerIdentity = {purpose?: string; diagnosticOnly?: boolean; acceptanceEligible?: boolean;
  artifactDigest: string; runId: string; artifactId: string; attempt: number; artifactName: string; producerJobId: number;
  sourceTreeSha?: string; sourceSignatureVerified?: boolean};
type PublishedWheel = ProducerIdentity & {adapter: 'python'; sourceTreeSha: string;
  sourceSignatureVerified: true; producerJob: string; platform: Platform; eventHeadSha: string};
type NativeVerify = typeof import('./native-cli-release.mjs')['verifyNativeCliRelease'];
type Registry = typeof import('./release-test-registry.mjs')['openReleaseTestRegistry'];
type NativeConsumerOptions = {packages: string; sourceSha: string; output: string;
  verify?: NativeVerify; openRegistry?: Registry;
  install?: (args: readonly string[], options: {cwd: string; env: NodeJS.ProcessEnv}) => unknown};
type ConsumerOptions = {packages: string; sourceSha: string; output: string;
  comparisonPath?: string; selection?: string; mode?: string; resourceObservations?: string; rowObservations?: string;
  install?: (args: readonly string[], cwd: string) => unknown};
type Binding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type CollectorSeries = {operation: string; query?: unknown; fixtureSha256: string; samples: {fixtureSha256: string}[]};
type FunctionalRow = {operation: string; expectedSha256?: string; actualSha256?: string; completed?: boolean};
type Collector = Binding & {sourceSha: string; functional: Binding & {rows: FunctionalRow[]};
  mode: string; comparison?: FixedComparison; firstFailure?: unknown; packageFailure?: unknown;
  installedPayloadsUnchanged: boolean; cleanup: {failure?: unknown; closed?: boolean;
    allChildrenExited?: boolean; allOriginalClientsClosed?: boolean}; latency: CollectorSeries[]};
type Boundary = {case: string; outcome: string};
type Boundaries = Binding & {rows: Boundary[]};
type Combined = Binding & {sourceSha: string; latency: CollectorSeries[];
  functional: Binding & {rows: FunctionalRow[]}; collectors: unknown[]; qualification: string;
  comparison?: FixedComparison; boundaries?: Boundaries};

const hash = (value: BinaryLike, algorithm = 'sha256', encoding: BinaryToTextEncoding = 'hex') =>
  createHash(algorithm).update(value).digest(encoding);
const positiveId = (value: unknown) => /^[1-9][0-9]*$/u.test(String(value ?? ''));

export async function readFixedSQLiteComparison(path: string, environment: unknown, load: string) {
  const bytes = await readFile(path);
  assert(bytes.length <= 16 * 1024 ** 2, 'Comparison exceeds bounded input');
  const comparison: FixedComparison = JSON.parse(bytes as unknown as string);
  assert.deepEqual(comparison.profile, calibrateSqliteComparisonProfile(comparison.baseline, comparison.resultControl),
    'Comparison differs from the baseline-only fixed policy');
  assert.deepEqual(comparison.baseline.environment, environment, 'Comparator environment differs');
  assert.equal(comparison.baseline.load, load, 'Comparator load differs');
  return comparison;
}

// The original run records the PR identity and workflow checkout. Git tree and
// parent verification still follow after the downloaded manifest is admitted.
function originalPerformanceMerge(repository: string, eventHeadSha: string, buildSourceSha: string,
  run: Run, diagnosticHeadComparison?: Ancestry) {
  assert.equal(run.event, 'pull_request', 'Only the original PR merge may differ from its event head');
  assert.equal(run.pull_requests.length, 1);
  const pr = run.pull_requests[0]!;
  assert(positiveId(pr.number));
  if (diagnosticHeadComparison !== undefined && pr.head.sha !== eventHeadSha) {
    // REST refreshes the associated PR head after later pushes. Only this
    // diagnostic entrance may bind that head to the immutable producer event.
    assert.equal(run.head_sha, eventHeadSha); assert.equal(run.head_commit.id, eventHeadSha);
    assert.match(pr.head.sha, /^[a-f0-9]{40}$/u);
    assert.equal(pr.head.ref, run.head_branch); assert.equal(typeof pr.head.ref, 'string');
    assert(pr.head.ref.length > 0); assert.equal(typeof pr.base.ref, 'string'); assert(pr.base.ref.length > 0);
    assert.equal(pr.url, `https://api.github.com/repos/${repository}/pulls/${pr.number}`);
    const comparison = diagnosticHeadComparison;
    assert.equal(comparison.html_url, `https://github.com/${repository}/compare/${eventHeadSha}...${pr.head.sha}`);
    assert.equal(comparison.status, 'ahead'); assert.equal(comparison.behind_by, 0);
    assert.equal(comparison.base_commit.sha, eventHeadSha);
    assert.equal(comparison.merge_base_commit.sha, eventHeadSha);
    assert(Number.isSafeInteger(comparison.total_commits) && comparison.total_commits > 0
      && comparison.total_commits <= 100, 'Historical diagnostic needs a complete bounded ancestry response');
    assert.equal(comparison.ahead_by, comparison.total_commits);
    assert.equal(comparison.commits.length, comparison.total_commits);
    assert.equal(comparison.commits.at(-1)!.sha, pr.head.sha);
  } else assert.equal(pr.head.sha, eventHeadSha);
  assert.match(pr.base.sha, /^[a-f0-9]{40}$/u);
  assert.equal(pr.head.repo.id, run.repository.id); assert.equal(pr.base.repo.id, run.repository.id);
  const reference = run.referenced_workflows.filter(value =>
    value.path === `${repository}/.github/workflows/performance-matrix.yml@${buildSourceSha}`);
  assert.equal(reference.length, 1, 'Built source is not the original recorded PR workflow source');
  assert.equal(reference[0]!.sha, buildSourceSha);
  assert.equal(reference[0]!.ref, `refs/pull/${pr.number}/merge`);
  return pr;
}

export function validatePerformancePackageProducer({repository, sourceSha, runId, artifactId,
  artifact, run, jobs, buildSourceSha}: ProducerMetadata) {
  assert.match(repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u);
  assert.match(sourceSha, /^[a-f0-9]{40}$/u);
  assert(positiveId(runId) && positiveId(artifactId), 'Exact producer run/artifact IDs are required');
  assert.equal(String(run.id), String(runId));
  assert.equal(run.repository.full_name, repository);
  assert(positiveId(run.repository.id));
  assert.equal(artifact.workflow_run.repository_id, run.repository.id);
  assert.equal(artifact.workflow_run.head_repository_id, run.repository.id);
  assert.match(artifact.digest, /^sha256:[a-f0-9]{64}$/u);
  assert.equal(run.head_sha, sourceSha, 'Producer event head differs from the selected reviewed head');
  assert.equal(run.path.split('@')[0], '.github/workflows/ci.yml');
  assert.equal(run.status, 'completed');
  assert(positiveId(run.run_attempt));
  assert.equal(String(artifact.id), String(artifactId));
  assert.equal(artifact.expired, false);
  assert.equal(String(artifact.workflow_run.id), String(runId));
  assert.equal(artifact.workflow_run.head_sha, sourceSha);
  // CI names this archive with its checkout SHA, not the REST event head.
  const prefix = `actql-client-packages-${runId}-${run.run_attempt}-`;
  assert.equal(typeof artifact.name, 'string'); assert(artifact.name.startsWith(prefix));
  const artifactSource = artifact.name.slice(prefix.length);
  assert.match(artifactSource, /^[a-f0-9]{40}$/u);
  if (artifactSource !== sourceSha) originalPerformanceMerge(repository, sourceSha, artifactSource, run);
  if (buildSourceSha !== undefined) assert.equal(artifact.name, prefix + buildSourceSha);
  const producers = jobs.filter(job => job.name === 'client-packages');
  assert.equal(producers.length, 1, 'Exactly one original Client package producer is required');
  assert.equal(producers[0]!.status, 'completed');
  assert.equal(producers[0]!.conclusion, 'success');
  assert.equal(producers[0]!.head_sha, sourceSha);
  assert(positiveId(producers[0]!.id));
  assert.equal(String(producers[0]!.run_id), String(runId));
  assert.equal(producers[0]!.run_attempt, run.run_attempt);
  return {repository, eventHeadSha: sourceSha, artifactDigest: artifact.digest, runId: String(runId), artifactId: String(artifactId),
    attempt: run.run_attempt, producerJobId: producers[0]!.id, artifactName: artifact.name,
    qualification: 'Successful package producer only; other source-run failures remain failures.'};
}

const nativeCpuPurpose = 'native-approval-cpu-diagnostic';
const nativeCpuProducerSteps = [
  'Produce normal selected Linux Local artifact',
  'Require Local payload in the selected npm cohort',
  'Require actual bounded Crypto allocator conformance',
];

export function validatePerformanceProcessPackageProducer(options: ProducerMetadata) {
  return validateProcessPackageProducer(options, 'acceptance');
}

// A named diagnostic entrance, never an option understood by formal acceptance.
export function validateNativeApprovalDiagnosticProducer(options: ProducerMetadata) {
  return validateProcessPackageProducer({...options, nativeApproval: true}, nativeCpuPurpose);
}

function validateProcessPackageProducer(options: ProducerMetadata, purpose: string) {
  const {repository, sourceSha, runId, artifactId, artifact, run, jobs, producerJob, adapter,
    nativeApproval = false} = options;
  assert.equal(typeof nativeApproval, 'boolean');
  assert(['native', 'python'].includes(adapter!));
  assert.match(repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u);
  assert.match(sourceSha, /^[a-f0-9]{40}$/u);
  assert(positiveId(runId) && positiveId(artifactId), 'Exact producer run/artifact IDs are required');
  assert.equal(typeof producerJob, 'string'); assert(producerJob!.trim().length > 0);
  assert.equal(String(run.id), String(runId));
  assert.equal(run.repository.full_name, repository);
  assert(positiveId(run.repository.id));
  assert.equal(artifact.workflow_run.repository_id, run.repository.id);
  assert.equal(artifact.workflow_run.head_repository_id, run.repository.id);
  assert.match(artifact.digest, /^sha256:[a-f0-9]{64}$/u);
  assert.equal(run.head_sha, sourceSha);
  assert.equal(run.path.split('@')[0], '.github/workflows/ci.yml');
  if (nativeApproval) {
    assert.equal(adapter, 'native'); assert.equal(producerJob, 'native-cli-linux-local');
    // The aggregate workflow status can lag its completed successful producer.
    // Record GitHub's scheduling state; the exact producer below owns admission.
    assert(['queued', 'requested', 'waiting', 'pending', 'in_progress', 'completed'].includes(run.status),
      'Unrecognized source workflow scheduling state');
  } else assert.equal(run.status, 'completed');
  assert(positiveId(run.run_attempt));
  assert.equal(String(artifact.id), String(artifactId)); assert.equal(artifact.expired, false);
  assert.equal(String(artifact.workflow_run.id), String(runId));
  assert.equal(artifact.workflow_run.head_sha, sourceSha);
  const selected = jobs.filter(job => job.name === producerJob);
  assert.equal(selected.length, 1, 'Exactly one selected normal package job is required');
  assert.equal(selected[0]!.status, 'completed');
  if (purpose === nativeCpuPurpose) {
    assert(['success', 'failure'].includes(selected[0]!.conclusion), 'Diagnostic producer did not complete normally');
    for (const name of nativeCpuProducerSteps) {
      const steps = selected[0]!.steps?.filter(step => step.name === name);
      assert.equal(steps?.length, 1, `One original successful producer step required: ${name}`);
      assert.equal(steps![0]!.status, 'completed'); assert.equal(steps![0]!.conclusion, 'success');
    }
  } else assert.equal(selected[0]!.conclusion, 'success');
  assert.equal(selected[0]!.head_sha, sourceSha);
  assert(positiveId(selected[0]!.id));
  assert.equal(String(selected[0]!.run_id), String(runId));
  assert.equal(selected[0]!.run_attempt, run.run_attempt);
  if (nativeApproval) assert.equal(artifact.name, `native-cli-linux-local-${runId}-${run.run_attempt}`);
  return {repository, eventHeadSha: sourceSha, artifactDigest: artifact.digest,
    ...(nativeApproval ? {sourceRunStatus: run.status, sourceRunConclusion: run.conclusion} : {}), adapter,
    runId: String(runId), artifactId: String(artifactId),
    attempt: run.run_attempt, producerJobId: selected[0]!.id, artifactName: artifact.name,
    ...(purpose === nativeCpuPurpose ? {purpose, diagnosticOnly: true, acceptanceEligible: false,
      producerJobConclusion: selected[0]!.conclusion,
      producerSteps: [...nativeCpuProducerSteps]}
      : nativeApproval ? {purpose: 'native-approval-acceptance', acceptanceEligible: true,
        producerJobConclusion: selected[0]!.conclusion} : {}),
    qualification: purpose === nativeCpuPurpose
      ? 'CPU diagnosis only; original producer and source-run failures remain failures; never acceptance evidence.'
      : nativeApproval
      ? 'Successful original Native package job only; final source-run CI acceptance remains separate.'
      : 'Original same-run artifact and selected package job only; installed payload and performance checks remain required.'};
}

export function validatePerformanceBuildSource(options: BuildInputs) {
  return validateBuildSource(options, 'acceptance');
}

export function validateNativeApprovalDiagnosticSource(options: BuildInputs) {
  return validateBuildSource({...options, nativeApproval: true}, nativeCpuPurpose);
}

// This is the original same-run event binding, shared by the pure guard and
// its metadata reader. A refreshed REST base never replaces the event tuple.
function originalNativeApprovalWorkflow(options: Inspection | BuildInputs, run: Run, pr: PullRequest,
  eventHeadSha: string, sourceSha: string, purpose: string) {
  assert(options.nativeApproval && options.adapter === 'native' && purpose === 'acceptance');
  const {runId, runAttempt, sourceSha: workflowSource, ref, event} = options.originalWorkflow!;
  assert.equal(runId, String(run.id)); assert.equal(runId, String(options.runId));
  assert.equal(runAttempt, String(run.run_attempt));
  assert.equal(workflowSource, sourceSha, 'Original workflow checkout differs');
  assert.equal(ref, `refs/pull/${pr.number}/merge`);
  assert.equal(event.repository.id, run.repository.id);
  assert.equal(event.repository.full_name, options.repository);
  assert.equal(event.number, pr.number); assert.equal(event.pull_request.number, pr.number);
  assert.equal(event.pull_request.head.repo.id, run.repository.id);
  assert.equal(event.pull_request.base.repo.id, run.repository.id);
  assert.equal(event.pull_request.head.sha, eventHeadSha);
  assert.match(event.pull_request.base.sha, /^[a-f0-9]{40}$/u);
  return {runId, runAttempt, sourceSha: workflowSource, ref, repository: options.repository,
    repositoryId: event.repository.id, prNumber: pr.number,
    eventBaseSha: event.pull_request.base.sha, eventHeadSha};
}

function assertBoundedGitAncestry(repository: string, base: string, head: string, comparison?: Ancestry) {
  assert.match(base, /^[a-f0-9]{40}$/u); assert.match(head, /^[a-f0-9]{40}$/u);
  if (base === head) {
    assert.equal(comparison, undefined, 'Equal commit identity needs no ancestry substitution');
    return;
  }
  assert(comparison && typeof comparison === 'object' && !Array.isArray(comparison),
    'Missing original repository ancestry comparison');
  assert.equal(comparison.html_url, `https://github.com/${repository}/compare/${base}...${head}`);
  assert.equal(comparison.status, 'ahead'); assert.equal(comparison.behind_by, 0);
  assert.equal(comparison.base_commit.sha, base); assert.equal(comparison.merge_base_commit.sha, base);
  assert(Number.isSafeInteger(comparison.total_commits) && comparison.total_commits > 0
    && comparison.total_commits <= 100, 'Ancestry comparison must be complete and bounded');
  assert.equal(comparison.ahead_by, comparison.total_commits);
  assert(Array.isArray(comparison.commits));
  assert.equal(comparison.commits.length, comparison.total_commits);
  assert.equal(new Set(comparison.commits.map(commit => {
    assert.match(commit.sha, /^[a-f0-9]{40}$/u); return commit.sha;
  })).size, comparison.total_commits);
  assert.equal(comparison.commits.at(-1)!.sha, head, 'Ancestry comparison ends at another head');
}

function validateBuildSource(options: BuildInputs, purpose: string) {
  const {sourceSha: eventHeadSha, manifest, manifestSha256, run, headCommit, sourceCommit} = options;
  const producer = purpose === nativeCpuPurpose ? validateNativeApprovalDiagnosticProducer(options)
    : options.nativeApproval || (options.adapter !== undefined && options.adapter !== 'node')
    ? validatePerformanceProcessPackageProducer(options)
    : validatePerformancePackageProducer({...options, buildSourceSha: manifest.sourceSha});
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.match(manifestSha256, /^[a-f0-9]{64}$/u);
  assert.equal(headCommit.sha, eventHeadSha);
  assert.equal(sourceCommit.sha, manifest.sourceSha);
  assert.match(headCommit.tree.sha, /^[a-f0-9]{40}$/u);
  assert.equal(sourceCommit.tree.sha, headCommit.tree.sha, 'Built source differs from the reviewed head tree');
  let relation = 'same-head', workflowEvent, baseAdvance;
  if (manifest.sourceSha !== eventHeadSha) {
    const pr = originalPerformanceMerge(options.repository, eventHeadSha, manifest.sourceSha, run,
      purpose === nativeCpuPurpose ? options.diagnosticHeadComparison : undefined);
    let originalBase = pr.base.sha;
    if (options.originalWorkflow !== undefined) {
      workflowEvent = originalNativeApprovalWorkflow(options, run, pr, eventHeadSha, manifest.sourceSha, purpose);
      originalBase = workflowEvent.eventBaseSha;
    }
    const parents = sourceCommit.parents.map(parent => parent.sha);
    if (workflowEvent !== undefined && parents[0] !== originalBase) {
      assert.equal(parents.length, 2, 'Advanced source must retain exactly two ordered parents');
      const actualBase = parents[0]!; assert.match(actualBase, /^[a-f0-9]{40}$/u);
      assert.equal(parents[1], eventHeadSha, 'Advanced source has another event head');
      const comparisons = options.baseAdvanceComparisons;
      assert(comparisons && typeof comparisons === 'object' && !Array.isArray(comparisons),
        'Missing constrained base-advance evidence');
      assert.deepEqual(Object.keys(comparisons).sort(), ['actualBaseToHead', 'eventBaseToActualBase']);
      assertBoundedGitAncestry(options.repository, originalBase, actualBase, comparisons.eventBaseToActualBase);
      assertBoundedGitAncestry(options.repository, actualBase, eventHeadSha, comparisons.actualBaseToHead);
      baseAdvance = {eventBaseSha: originalBase, actualBaseSha: actualBase, eventHeadSha};
    } else {
      assert.deepEqual(parents, [originalBase, eventHeadSha],
        'Built source does not have the original PR base/head parents');
    }
    relation = 'pull-request-merge';
  }
  return {...producer, sourceSha: manifest.sourceSha, sourceTreeSha: sourceCommit.tree.sha,
    sourceParents: sourceCommit.parents.map(parent => parent.sha), manifestSha256, relation,
    ...(workflowEvent === undefined ? {} : {workflowEvent}),
    ...(baseAdvance === undefined ? {} : {baseAdvance})};
}

export function validateNativeApprovalSource(options: BuildInputs) {
  return validatePerformanceBuildSource({...options, nativeApproval: true});
}

const ordinaryPythonWheelPlatforms = ['linux-x64', 'darwin-arm64'] as const;
const ordinaryPythonWheelRequiredSteps = [
  'Build normal wheels and accept fresh installed Python consumers',
  'Accept the minimum Python version from the same normal wheels',
  'Accept the latest Python version from the same normal wheels',
  'Record acceptance of this source and wheel platform',
  'Preserve wheel acceptance and step timing diagnostics',
];

function exactWheelSelectionFields(value: unknown, fields: readonly string[]) {
  assert(value !== null && typeof value === 'object' && !Array.isArray(value), 'Expected an ordinary wheel selection record');
  assert.deepEqual(Object.keys(value).sort(), fields.toSorted(), 'Unexpected ordinary wheel selection fields');
}

export async function admitOrdinaryPythonWheelPair({sourceSha, selection, repository, token}:
  {sourceSha: string; selection: WheelSelection; repository: string; token?: string}, fetchMetadata: MetadataFetcher = fetch) {
  assert.match(sourceSha, /^[a-f0-9]{40}$/u, 'Exact original Python wheel source is required');
  exactWheelSelectionFields(selection, ['runId', 'attempt', ...ordinaryPythonWheelPlatforms]);
  const {runId, attempt} = selection;
  assert(typeof runId === 'string' && positiveId(runId), 'Exact ordinary wheel producer run ID is required');
  assert(typeof attempt === 'string' && positiveId(attempt), 'Exact ordinary wheel producer run attempt is required');
  const choices = ordinaryPythonWheelPlatforms.map(platform => {
    const input = selection[platform];
    exactWheelSelectionFields(input, ['artifactId', 'producerJob']);
    const {artifactId, producerJob} = input;
    assert(typeof artifactId === 'string' && positiveId(artifactId), 'Exact ordinary wheel artifact ID is required');
    assert.match(producerJob, /^python-wheels \([A-Za-z0-9., _-]+\)$/u, 'Expected the ordinary Python wheel job');
    assert.equal(producerJob.slice('python-wheels ('.length, -1).split(',')[0]!.trim(), platform,
      'Foreign ordinary wheel producer platform');
    return {platform, artifactId, producerJob};
  });
  assert.notEqual(choices[0]!.artifactId, choices[1]!.artifactId, 'Platforms must select distinct ordinary wheel artifacts');
  const producers = await Promise.all(choices.map(async ({platform, artifactId, producerJob}) => {
    const producer = await inspectPerformancePackageProducer({
      repository, sourceSha, runId, artifactId, producerJob, token, adapter: 'python',
      ordinaryPythonWheel: {platform, attempt},
    }, fetchMetadata) as Awaited<ReturnType<typeof inspectPerformancePackageProducer>> & {sourceTreeSha: string};
    return {platform, producerJob, ...producer};
  }));
  assert.notEqual(producers[0]!.producerJobId, producers[1]!.producerJobId, 'Platforms must have distinct ordinary wheel jobs');
  assert.notEqual(producers[0]!.artifactDigest, producers[1]!.artifactDigest, 'Platform ordinary wheel archives must differ');
  assert.equal(producers[0]!.sourceTreeSha, producers[1]!.sourceTreeSha, 'Ordinary wheel producer source trees differ');
  return {sourceSha, runId, attempt, producers};
}

export function selectOriginalPythonWheelMember(original: Uint8Array, expectedSha256: string, sourceSha: string, platform: Platform) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u, 'Expected authenticated ordinary wheel selection digest');
  assert.match(sourceSha, /^[a-f0-9]{40}$/u, 'Expected signed ordinary wheel source');
  assert(ordinaryPythonWheelPlatforms.includes(platform), 'Foreign ordinary wheel platform');
  assert(original.length > 0 && original.length <= 65536, 'Invalid ordinary wheel producer receipt extent');
  assert.equal(hash(original), expectedSha256, 'Foreign authenticated Python wheel selection bytes');
  const selection: {sourceSha: string; runId: string; attempt: string; producers: [PublishedWheel, PublishedWheel]} = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(original));
  exactWheelSelectionFields(selection, ['sourceSha', 'runId', 'attempt', 'producers']);
  assert.equal(selection.sourceSha, sourceSha, 'Foreign signed Python wheel selection');
  assert(typeof selection.runId === 'string' && positiveId(selection.runId) &&
    typeof selection.attempt === 'string' && positiveId(selection.attempt), 'Invalid original wheel run and attempt');
  assert(Array.isArray(selection.producers), 'Expected both original Python wheel producers');
  assert.deepEqual(selection.producers.map(producer => producer?.platform), ordinaryPythonWheelPlatforms,
    'Expected both original Python wheel producers');
  for (const producer of selection.producers) {
    assert(producer.adapter === 'python' && producer.sourceSignatureVerified === true,
      'Expected signed ordinary wheel source');
    assert.equal(producer.eventHeadSha, sourceSha, 'Foreign signed ordinary wheel source');
    assert.equal(producer.runId, selection.runId, 'Foreign ordinary wheel run');
    assert.equal(String(producer.attempt), selection.attempt, 'Foreign ordinary wheel attempt');
    assert(typeof producer.artifactId === 'string' && positiveId(producer.artifactId) &&
      Number.isSafeInteger(producer.producerJobId) && positiveId(producer.producerJobId),
    'Invalid original wheel artifact or job identity');
    assert.match(producer.sourceTreeSha, /^[a-f0-9]{40}$/u, 'Missing ordinary wheel source tree');
    assert.match(producer.artifactDigest, /^sha256:[a-f0-9]{64}$/u, 'Missing ordinary wheel archive digest');
    assert.equal(producer.artifactName, `python-wheel-acceptance-${producer.platform}-${selection.runId}-${selection.attempt}`,
      'Foreign ordinary wheel archive name');
    assert.match(producer.producerJob, /^python-wheels \([A-Za-z0-9., _-]+\)$/u, 'Foreign ordinary wheel producer job');
    assert.equal(producer.producerJob.slice('python-wheels ('.length, -1).split(',')[0]!.trim(), producer.platform,
      'Foreign ordinary wheel producer platform');
  }
  const [linux, darwin] = selection.producers;
  assert.equal(linux.sourceTreeSha, darwin.sourceTreeSha, 'Ordinary wheel source trees differ');
  assert(linux.artifactId !== darwin.artifactId && linux.artifactDigest !== darwin.artifactDigest &&
    linux.producerJobId !== darwin.producerJobId, 'Ordinary platforms reused a producer or archive');
  return selection.producers.find(producer => producer.platform === platform)!;
}

export async function inspectPerformancePackageProducer(options: Inspection, fetchMetadata: MetadataFetcher = fetch) {
  return inspectPackageProducer(options, fetchMetadata, 'acceptance');
}

export async function inspectNativeApprovalDiagnosticProducer(options: Inspection, fetchMetadata: MetadataFetcher = fetch) {
  return inspectPackageProducer({...options, nativeApproval: true}, fetchMetadata, nativeCpuPurpose);
}

async function inspectPackageProducer(options: Inspection, fetchMetadata: MetadataFetcher, purpose: string) {
  const {repository, runId, artifactId, token} = options;
  assert.match(repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u);
  assert(positiveId(runId) && positiveId(artifactId), 'Missing original package artifact');
  assert.equal(typeof token, 'string'); assert(token!.length > 0);
  async function get<T>(path: string): Promise<T> {
    const response = await fetchMetadata(`https://api.github.com/repos/${repository}/${path}`, {
      headers: {Accept: 'application/vnd.github+json', Authorization: `Bearer ${token}`,
        'X-GitHub-Api-Version': '2022-11-28'}, signal: AbortSignal.timeout(30_000), redirect: 'error',
    });
    assert.equal(response.ok, true, `Cannot read original package metadata: ${response.status}`);
    const text = await response.text(); assert(Buffer.byteLength(text) <= 8 * 1024 ** 2);
    return JSON.parse(text);
  }
  const run = await get<Run>(`actions/runs/${runId}`);
  const wheel = options.ordinaryPythonWheel;
  if (wheel !== undefined) {
    assert.equal(options.adapter, 'python');
    assert.equal(String(run.run_attempt), wheel.attempt, 'Foreign ordinary wheel producer run attempt');
    assert(['push', 'schedule', 'workflow_dispatch'].includes(run.event),
      'Ordinary release wheels must come from CI on the fixed source ref');
  }
  const artifact = await get<Artifact>(`actions/artifacts/${artifactId}`);
  const jobs: Job[] = [];
  let complete = false;
  for (let page = 1; page <= 10; page++) {
    const result = await get<{jobs: Job[]; total_count: number}>(`actions/runs/${runId}/attempts/${run.run_attempt}/jobs?per_page=100&page=${page}`);
    assert(Array.isArray(result.jobs)); jobs.push(...result.jobs);
    if (jobs.length >= result.total_count) { complete = true; break; }
  }
  assert(complete, 'Incomplete producer job inventory');
  const validateProducer = purpose === nativeCpuPurpose ? validateNativeApprovalDiagnosticProducer
    : options.nativeApproval || (options.adapter !== undefined && options.adapter !== 'node')
    ? validatePerformanceProcessPackageProducer : validatePerformancePackageProducer;
  if (options.packages !== undefined || (options.nativeApproval && options.nativePackages !== undefined)) {
    validateProducer({...options, run, artifact, jobs});
    const adapter = options.adapter ?? 'node';
    const manifestFile = {node: 'packed-client-packages.json', native: 'release.json', python: 'cohort.json'}[adapter];
    assert(manifestFile, 'Exact package adapter is required');
    const bytes = await readFile(join((options.packages ?? options.nativePackages)!, manifestFile));
    assert(bytes.length <= 8 * 1024 ** 2, 'Package manifest exceeds bounded input');
    const original = JSON.parse(bytes as unknown as string) as {revision: string; source_sha: string; tarballs: Record<string, string>} &
      Partial<Parameters<typeof import('./native-cli-release.mjs')['admitNativeReleaseManifest']>[0]>;
    let manifest;
    if (adapter === 'native') {
      const {admitNativeReleaseManifest} = await import('./native-cli-release.mjs');
      manifest = admitNativeReleaseManifest(original as Parameters<typeof admitNativeReleaseManifest>[0]);
    } else if (adapter === 'node') {
      assert.deepEqual(Object.keys(original).sort(), ['revision', 'tarballs']);
      assert.deepEqual(Object.keys(original.tarballs).sort(), [...CLIENT_PACKAGES].sort());
      for (const digest of Object.values(original.tarballs)) assert.match(digest, /^[a-f0-9]{64}$/u);
      manifest = {sourceSha: original.revision};
    } else manifest = {sourceSha: original.source_sha};
    assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
    const headCommit = await get<Commit>(`git/commits/${options.sourceSha}`);
    const sourceCommit = manifest.sourceSha === options.sourceSha ? headCommit
      : await get<Commit>(`git/commits/${manifest.sourceSha}`);
    let diagnosticHeadComparison;
    if (purpose === nativeCpuPurpose && manifest.sourceSha !== options.sourceSha
      && run.pull_requests?.length === 1 && run.pull_requests[0]!.head.sha !== options.sourceSha) {
      assert.match(options.sourceSha, /^[a-f0-9]{40}$/u);
      const currentHead = run.pull_requests[0]!.head.sha; assert.match(currentHead, /^[a-f0-9]{40}$/u);
      diagnosticHeadComparison = await get<Ancestry>(`compare/${options.sourceSha}...${currentHead}?per_page=100&page=1`);
    }
    let baseAdvanceComparisons;
    if (options.originalWorkflow !== undefined && manifest.sourceSha !== options.sourceSha) {
      const pr = originalPerformanceMerge(repository, options.sourceSha, manifest.sourceSha, run);
      const original = originalNativeApprovalWorkflow(options, run, pr, options.sourceSha, manifest.sourceSha, purpose);
      assert.equal(sourceCommit.parents.length, 2, 'Advanced source must retain exactly two ordered parents');
      assert.equal(sourceCommit.parents[1]!.sha, options.sourceSha);
      const actualBase = sourceCommit.parents[0]!.sha; assert.match(actualBase, /^[a-f0-9]{40}$/u);
      if (actualBase !== original.eventBaseSha) {
        baseAdvanceComparisons = {
          eventBaseToActualBase: await get<Ancestry>(`compare/${original.eventBaseSha}...${actualBase}?per_page=100&page=1`),
          actualBaseToHead: actualBase === options.sourceSha ? undefined
            : await get<Ancestry>(`compare/${actualBase}...${options.sourceSha}?per_page=100&page=1`),
        };
      }
    }
    const binding: ReturnType<typeof validateBuildSource> & {manifestFile: string; archiveSha256?: string} = {...validateBuildSource({...options, run, artifact, jobs, manifest, diagnosticHeadComparison,
      baseAdvanceComparisons,
      manifestSha256: hash(bytes), headCommit, sourceCommit}, purpose), manifestFile};
    if (purpose === nativeCpuPurpose) {
      // Recheck the exact downloaded archive before the checkout changes. Member
      // verification still runs on the original source before any consumer starts.
      const zip = await openArtifactZip(options.diagnosticArchive!, {expectedSha256: binding.artifactDigest});
      try {
        assert.equal(hash(await zip.read('release/release.json')), binding.manifestSha256);
        binding.archiveSha256 = zip.sha256;
      } finally {await zip.close();}
    }
    return binding;
  }
  const producer = validateProducer({...options, run, artifact, jobs});
  if (wheel === undefined) return producer;
  assert.equal(producer.artifactName, `python-wheel-acceptance-${wheel.platform}-${runId}-${wheel.attempt}`,
    'Foreign ordinary wheel artifact name');
  const job = jobs.find(row => row.id === producer.producerJobId);
  for (const name of ordinaryPythonWheelRequiredSteps) {
    const steps = job!.steps?.filter(step => step.name === name);
    assert.equal(steps?.length, 1, `Expected one original Python wheel producer step: ${name}`);
    assert.equal(steps![0]!.status, 'completed');
    assert.equal(steps![0]!.conclusion, 'success');
  }
  const commit = await get<Commit>(`git/commits/${options.sourceSha}`);
  assert.equal(commit.sha, options.sourceSha, 'Foreign signed ordinary wheel source');
  assert.match(commit.tree?.sha, /^[a-f0-9]{40}$/u, 'Missing signed ordinary wheel source tree');
  assert(commit.verification?.verified === true && commit.verification.reason === 'valid',
    'Expected a verified signature for the original ordinary wheel source');
  return {...producer, sourceTreeSha: commit.tree.sha, sourceSignatureVerified: true};
}

// Only the verified release manifest and its original npm archives are needed.
// The bounded reader rejects unsafe ZIP names and verifies the complete archive
// digest before any bytes are written or any archived code can run.
export async function extractNativeApprovalDiagnosticArtifact({archive, producer, output}: {archive: string; producer: ProducerIdentity; output: string}) {
  assert.equal(producer.purpose, nativeCpuPurpose);
  assert.equal(producer.diagnosticOnly, true); assert.equal(producer.acceptanceEligible, false);
  const zip = await openArtifactZip(archive, {expectedSha256: producer.artifactDigest});
  try {
    const bytes = await zip.read('release/release.json');
    assert(bytes.length <= 8 * 1024 ** 2, 'Package manifest exceeds bounded input');
    const {admitNativeReleaseManifest} = await import('./native-cli-release.mjs');
    const manifest = admitNativeReleaseManifest(JSON.parse(bytes as unknown as string));
    for (const item of manifest.packages) {
      assert.equal(item.file, `${item.name.replace('@', '').replace('/', '-')}-${manifest.cohort.packageVersion}.tgz`);
      assert.equal(basename(item.file), item.file);
    }
    await mkdir(output);
    await writeFile(join(output, 'release.json'), bytes, {flag: 'wx'});
    for (const item of manifest.packages) {
      const body = await zip.read(`release/${item.file}`);
      assert.equal(body.length, item.bytes); assert.equal(hash(body), item.sha256);
      await writeFile(join(output, item.file), body, {flag: 'wx'});
    }
    return {purpose: nativeCpuPurpose, acceptanceEligible: false, archiveSha256: zip.sha256,
      manifestSha256: hash(bytes)};
  } finally {await zip.close();}
}

export async function prepareOrdinaryNativePerformanceConsumer({packages, sourceSha, output,
  verify, openRegistry, install}: NativeConsumerOptions) {
  packages = resolve(packages); output = resolve(output);
  verify ??= (await import('./native-cli-release.mjs')).verifyNativeCliRelease;
  openRegistry ??= (await import('./release-test-registry.mjs')).openReleaseTestRegistry;
  const manifest = await verify(packages);
  assert.equal(manifest.sourceSha, sourceSha, 'Native packages differ from the checked source');
  await mkdir(output);
  const registry = await openRegistry([{directory: packages, manifest}]);
  try {
    const env = {...process.env};
    for (const key of Object.keys(env)) if (/^npm_config_/iu.test(key)) delete env[key];
    Object.assign(env, {npm_config_registry: registry.url,
      npm_config_cache: join(output, 'npm-cache'), npm_config_userconfig: join(output, 'npmrc'),
      npm_config_globalconfig: join(output, 'npmrc-global'), npm_config_update_notifier: 'false',
      npm_config_proxy: '', npm_config_https_proxy: '', NO_PROXY: '127.0.0.1,localhost'});
    delete env.NODE_PATH;
    await writeFile(env.npm_config_userconfig!, `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
    await writeFile(env.npm_config_globalconfig!, '');
    install ??= async (args, options) => promisify(execFile)('npm', args,
      {...options, timeout: 120_000, maxBuffer: 8 * 1024 ** 2});
    await install(['install', '-g', '--prefix', output, '--ignore-scripts', '--no-audit', '--no-fund',
      `actql@${manifest.cohort.packageVersion}`], {cwd: output, env});
    return {consumer: join(output, 'lib/node_modules/actql'), sourceSha};
  } finally { await registry.close(); }
}

export async function prepareOrdinaryPerformanceConsumer({packages, sourceSha, output, comparisonPath, selection, mode, resourceObservations, rowObservations,
  install = (args, cwd) => execFileSync('npm', args, {cwd, stdio: 'inherit', timeout: 120_000})}: ConsumerOptions) {
  let protocol;
  if (selection === undefined) {
    assert(mode === undefined || mode === 'record-only', 'Only record-only mode is allowed without a priority selection');
    assert.equal(resourceObservations, undefined, 'Resource observations require the explicit priority selection');
    assert.equal(rowObservations, undefined, 'Row observations require the explicit priority selection');
    protocol = nodeOperationProtocol(mode ?? 'final');
  } else {
    assert.equal(selection, 'priority-transition', 'Unknown performance selection');
    assert.equal(comparisonPath, undefined, 'Priority controls do not use the full-release comparator');
    protocol = nodePriorityProtocol(mode ?? 'diagnostic', resourceObservations, rowObservations);
  }
  packages = resolve(packages); output = resolve(output);
  const {manifest, tarballs} = await verifyPackedOrdinaryNodePackages({packages, sourceSha, output}, {createOutput: true});
  // Keep the formal manifest beside its unchanged tarballs. The collector
  // reads those exact files; no source overlay or rebuilt package is allowed.
  const manifestPath = join(packages, 'ordinary-operation-packages.json');
  await writeFile(manifestPath, JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
  const consumer = join(output, 'consumer'); await mkdir(consumer);
  await writeFile(join(consumer, 'package.json'), '{"private":true,"type":"module"}\n');
  await install(['install', '--no-audit', '--no-fund', '--no-save', ...tarballs], consumer);
  for (const pkg of manifest.packages) {
    assert.deepEqual(await inventory(join(consumer, 'node_modules', pkg.name)), pkg.files,
      `Installed ${pkg.name} differs from its original tarball`);
  }
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0]!.model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  const controls: {sourceSha: string; cohortSha256: string; environment: typeof environment; load: string; historyProtocolSha256: string; comparison?: FixedComparison} = {sourceSha, cohortSha256: hash(await readFile(manifestPath)), environment, load: 'isolated',
    historyProtocolSha256: hash(JSON.stringify(protocol))};
  if (comparisonPath) controls.comparison = await readFixedSQLiteComparison(comparisonPath, environment, controls.load);
  await writeFile(join(output, 'controls.json'), JSON.stringify(controls, null, 2) + '\n', {flag: 'wx'});
  return {manifestPath, consumer, controlsPath: join(output, 'controls.json')};
}

// Join only these existing collectors' actual reports. Missing families stay
// absent for the full assessor; no counters, samples or successful rows are made up.
export async function combineOrdinaryPerformanceMeasurements(root: string) {
  root = resolve(root);
  const controls = JSON.parse(await readFile(join(root, 'prepared/controls.json'), 'utf8'));
  const manifest = await readFile(join(root, 'packages/ordinary-operation-packages.json'));
  assert.equal(controls.cohortSha256, hash(manifest));
  assert.equal(controls.sourceSha, JSON.parse(manifest as unknown as string).sourceSha);
  assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodeOperationProtocol('final'))));
  const binding = {cohortSha256: controls.cohortSha256,
    environmentSha256: hash(JSON.stringify(controls.environment)),
    historyProtocolSha256: controls.historyProtocolSha256};
  const combined: Combined = {sourceSha: controls.sourceSha, ...binding, latency: [],
    functional: {...binding, rows: []}, collectors: [],
    qualification: 'Actual warm, process and selected boundary reports only; unmeasured release gates remain incomplete.'};
  if (controls.comparison) {
    assert.deepEqual(controls.comparison.profile, calibrateSqliteComparisonProfile(controls.comparison.baseline, controls.comparison.resultControl),
      'Comparison differs from the baseline-only fixed policy');
    assert.deepEqual(controls.comparison.baseline.environment, controls.environment, 'Comparator environment differs');
    assert.equal(controls.comparison.baseline.load, controls.load, 'Comparator load differs');
    combined.comparison = controls.comparison;
  }
  for (const [family, operations] of Object.entries({warm: ['warm-select', 'warm-result', 'warm-status',
    ...nodeWarmSmallQueryFixtures.map(fixture => fixture.operation)],
    'cold-existing': ['cold-existing'], 'first-init': ['first-init']})) {
    const directory = join(root, 'measurement', family);
    let bytes;
    try { bytes = await readFile(join(directory, 'measurements.json')); }
    catch (error) { if ((error as NodeJS.ErrnoException).code === 'ENOENT') continue; throw error; }
    assert(bytes.length <= 16 * 1024 ** 2, 'Collector report exceeds assessor input bound');
    const report: Collector = JSON.parse(bytes as unknown as string);
    assert.equal(report.sourceSha, combined.sourceSha, 'Collector source differs');
    for (const [key, value] of Object.entries(binding) as [keyof Binding, string][]) {
      assert.equal(report[key], value, `Collector ${key} differs`);
      assert.equal(report.functional[key], value, `Functional ${key} differs`);
    }
    assert.equal(report.mode, 'final');
    if (family === 'warm') assert.deepEqual(report.comparison, controls.comparison,
      'Collector comparison differs from the fixed pre-measurement profile');
    assert(report.firstFailure == null && report.packageFailure == null,
      'Collector recorded a public operation or package failure');
    assert.equal(report.installedPayloadsUnchanged, true, 'Collector package verification did not complete');
    assert(report.cleanup && report.cleanup.failure == null, 'Collector cleanup failed or is missing');
    if (family === 'warm') assert.equal(report.cleanup.closed, true, 'Original warm Client was not closed');
    else {
      assert.equal(report.cleanup.allChildrenExited, true, 'Original child processes did not exit');
      assert.equal(report.cleanup.allOriginalClientsClosed, true, 'Original child Clients were not closed');
    }
    const seen = new Set();
    for (const series of report.latency) {
      assert(operations.includes(series.operation) && !seen.has(series.operation), 'Foreign or duplicate operation');
      seen.add(series.operation);
      const fixture = nodeWarmSmallQueryFixtures.find(value => value.operation === series.operation);
      if (fixture) {
        assert.deepEqual(series.query, fixture, 'Collector query differs from the fixed protocol');
        const fixtureSha256 = hash(JSON.stringify(fixture));
        assert.equal(series.fixtureSha256, fixtureSha256, 'Collector query identity differs');
        assert(series.samples.every(sample => sample.fixtureSha256 === fixtureSha256),
          'Raw sample query identity differs');
      }
    }
    assert(report.functional.rows.every(row => seen.has(row.operation)));
    for (const row of report.functional.rows) {
      const fixture = nodeWarmSmallQueryFixtures.find(value => value.operation === row.operation);
      if (fixture) {
        const expectedSha256 = hash(JSON.stringify(fixture.expected));
        assert.equal(row.expectedSha256, expectedSha256, 'Functional query oracle differs');
        if (row.completed === true) assert.equal(row.actualSha256, expectedSha256,
          'Completed functional query result differs');
      }
    }
    const raw = await readFile(join(directory, 'samples.jsonl'), 'utf8');
    assert(Buffer.byteLength(raw) <= 16 * 1024 ** 2, 'Raw samples exceed assessor input bound');
    assert.deepEqual(raw.split('\n').filter(Boolean).map(line => JSON.parse(line)),
      report.latency.flatMap(series => series.samples.map(sample => ({operation: series.operation, ...sample}))),
      'Raw measurements differ from collector samples');
    combined.latency.push(...report.latency);
    combined.functional.rows.push(...report.functional.rows);
    combined.collectors.push({family, reportSha256: hash(bytes), rawSha256: hash(raw),
      cleanup: report.cleanup, firstFailure: report.firstFailure ?? null});
  }
  let boundaryBytes;
  try {boundaryBytes = await readFile(join(root, 'measurement/used-material/boundaries.json'));}
  catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
  if (boundaryBytes) {
    assert(boundaryBytes.length <= 16 * 1024 ** 2, 'Boundary report exceeds assessor input bound');
    const report = JSON.parse(boundaryBytes as unknown as string);
    assert.equal(report.sourceSha, combined.sourceSha, 'Boundary source differs');
    for (const [key, value] of Object.entries(binding) as [keyof Binding, string][]) {
      assert.equal(report[key], value, `Boundary ${key} differs`);
      assert.equal(report.boundaries[key], value, `Boundary section ${key} differs`);
    }
    assert.equal(hash(JSON.stringify(report.historyProtocol)), binding.historyProtocolSha256,
      'Boundary experiment protocol differs');
    assert.equal(report.mode, 'final');
    assert(report.firstFailure == null && report.packageFailure == null, 'Boundary operation or package failed');
    assert.equal(report.installedPayloadsUnchanged, true, 'Boundary package verification did not complete');
    assert(report.cleanup?.closed === true && report.cleanup.failure == null, 'Boundary original Client cleanup failed');
    assert.equal(report.latencyMeasured, false); assert.equal(report.fullAcceptance, false);
    assert.equal(report.boundaries.rows.length, 1, 'Exactly one selected boundary observation required');
    const row = report.boundaries.rows[0];
    assert.equal(row.case, 'used-row-tamper');
    assert(['rejected', 'succeeded'].includes(row.outcome), 'Selected boundary outcome is missing');
    assert.deepEqual(row, report.observedBoundary, 'Selected boundary observation differs');
    assert.equal(report.selectedBoundaryPassed, row.outcome === 'rejected');
    // A successful corrupt read is a failing observation, not missing coverage.
    combined.boundaries = report.boundaries;
    combined.collectors.push({family: 'used-material', reportSha256: hash(boundaryBytes),
      cleanup: report.cleanup, firstFailure: null, packageFailure: null});
  }
  const output = join(root, 'measurements.json');
  await writeFile(output, JSON.stringify(combined, null, 2) + '\n', {flag: 'wx'});
  return output;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [command, ...args] = process.argv.slice(2);
    if (command === 'admit-python-wheel-pair') {
      assert.equal(args.length, 1);
      const selection = process.env.PYTHON_WHEEL_COHORT;
      assert(typeof selection === 'string' && Buffer.byteLength(selection) <= 4096, 'Missing bounded ordinary wheel selection');
      console.log(JSON.stringify(await admitOrdinaryPythonWheelPair({sourceSha: args[0]!,
        selection: JSON.parse(selection), repository: process.env.GITHUB_REPOSITORY!, token: process.env.GITHUB_TOKEN})));
    } else if (command === 'extract-python-wheel-pair-member') {
      assert.equal(args.length, 7);
      const [sourceSha, platform, expectedVersion, receiptPath, receiptSha256, archive, output] = args as [string, Platform, string, string, string, string, string];
      const raw = await readFile(resolve(receiptPath));
      const producer = selectOriginalPythonWheelMember(raw, receiptSha256, sourceSha, platform);
      const {extractPythonPerformanceArtifact} = await import('./python-performance-artifact.mjs');
      const result = await extractPythonPerformanceArtifact({archive: resolve(archive), producer,
        output: resolve(output), expectedVersion});
      assert.equal(result.platform, platform, 'Foreign normal wheel platform');
      console.log(JSON.stringify(result));
    } else if (['inspect-producer', 'inspect-process-producer', 'inspect-native-approval-producer',
      'inspect-native-approval-source', 'inspect-native-approval-cpu-producer',
      'inspect-native-approval-cpu-source', 'inspect-source'].includes(command!)) {
      const nativeApproval = command!.startsWith('inspect-native-approval-');
      const diagnostic = command!.startsWith('inspect-native-approval-cpu-');
      assert.equal(args.length, command === 'inspect-native-approval-cpu-source' ? 2
        : ['inspect-native-approval-source', 'inspect-source'].includes(command) ? 1 : 0);
      if (command === 'inspect-source') assert(['node', 'native', 'python'].includes(process.env.PACKAGE_ADAPTER!));
      if (command === 'inspect-process-producer') {
        assert(['native', 'python'].includes(process.env.PACKAGE_ADAPTER!), 'Exact process adapter is required');
      }
      const inspect = diagnostic ? inspectNativeApprovalDiagnosticProducer : inspectPerformancePackageProducer;
      let originalWorkflow;
      if (command === 'inspect-native-approval-source' && process.env.GITHUB_EVENT_NAME === 'pull_request') {
        const bytes = await readFile(process.env.GITHUB_EVENT_PATH!);
        assert(bytes.length <= 8 * 1024 ** 2, 'Original workflow event exceeds bounded input');
        originalWorkflow = {runId: process.env.GITHUB_RUN_ID, runAttempt: process.env.GITHUB_RUN_ATTEMPT,
          sourceSha: process.env.GITHUB_SHA, ref: process.env.GITHUB_REF, event: JSON.parse(bytes as unknown as string)};
      }
      console.log(JSON.stringify(await inspect({repository: process.env.GITHUB_REPOSITORY!,
        ...(originalWorkflow === undefined ? {} : {originalWorkflow}),
        sourceSha: process.env.PACKAGE_EVENT_HEAD_SHA ?? process.env.GITHUB_SHA!,
        runId: process.env.PACKAGE_RUN_ID!,
        artifactId: process.env.PACKAGE_ARTIFACT_ID!, token: process.env.GITHUB_TOKEN,
        ...(nativeApproval ? {adapter: 'native', producerJob: process.env.PACKAGE_PRODUCER_JOB,
          nativeApproval: true, ...(args.length ? {nativePackages: resolve(args[0]!)} : {}),
          ...(diagnostic && args.length ? {diagnosticArchive: resolve(args[1]!)} : {})} : {}),
        ...(command === 'inspect-source' ? {adapter: process.env.PACKAGE_ADAPTER as Adapter, packages: resolve(args[0]!),
          ...(process.env.PACKAGE_ADAPTER === 'node' ? {} : {producerJob: process.env.PACKAGE_PRODUCER_JOB})} : {}),
        ...(command === 'inspect-process-producer' ? {adapter: process.env.PACKAGE_ADAPTER as Adapter,
          producerJob: process.env.PACKAGE_PRODUCER_JOB} : {})})));
    } else if (command === 'extract-native-approval-cpu-artifact') {
      assert.equal(args.length, 3);
      console.log(JSON.stringify(await extractNativeApprovalDiagnosticArtifact({archive: resolve(args[0]!),
        producer: JSON.parse(await readFile(resolve(args[1]!), 'utf8')), output: resolve(args[2]!)})));
    } else if (command === 'prepare-native') {
      assert.equal(args.length, 3);
      const before = checkoutState(process.cwd());
      assert(before.clean && before.revision === args[1]!, 'Performance checkout differs from the package source');
      console.log(JSON.stringify(await prepareOrdinaryNativePerformanceConsumer({packages: args[0]!,
        sourceSha: args[1]!, output: args[2]!})));
      assert.deepEqual(checkoutState(process.cwd()), before);
    } else if (command === 'combine') {
      assert.equal(args.length, 1);
      console.log(await combineOrdinaryPerformanceMeasurements(args[0]!));
    } else {
      assert.equal(command, 'prepare');
      assert(args.length >= 3 && (args.length - 3) % 2 === 0);
      const options: Partial<ConsumerOptions> = {};
      for (let i = 3; i < args.length; i += 2) {
        const key = ({'--comparison': 'comparisonPath', '--selection': 'selection', '--mode': 'mode',
          '--resource-observations': 'resourceObservations', '--row-observations': 'rowObservations'} as Record<string, 'comparisonPath' | 'selection' | 'mode' | 'resourceObservations' | 'rowObservations'>)[args[i]!];
        assert(key && !Object.hasOwn(options, key), 'Unknown or duplicate preparation option');
        options[key] = args[i + 1];
      }
      const before = checkoutState(process.cwd());
      assert(before.clean && before.revision === args[1]!, 'Performance checkout differs from the package source');
      const result = await prepareOrdinaryPerformanceConsumer({packages: args[0]!,
        sourceSha: args[1]!, output: args[2]!, ...options});
      assert.deepEqual(checkoutState(process.cwd()), before, 'Source changed during consumer preparation');
      console.log(JSON.stringify(result));
    }
  } catch (error) { console.error((error as Error).message); process.exitCode = 1; }
}
