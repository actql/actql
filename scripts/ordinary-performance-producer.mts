import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';
import {hash, nativeCpuPurpose} from './ordinary-package-artifacts.mjs';

type GitHubId = string | number;
type CommitRef = {sha: string};
type RepositoryRef = {id: GitHubId};
type Repository = RepositoryRef & {full_name: string};
type BranchCommit = CommitRef & {ref: string; repo: RepositoryRef};
type PullRequest = {number: number; head: BranchCommit; base: BranchCommit; url: string};
type Reference = {path: string; sha: string; ref: string};
type SourceRun = {
  id: GitHubId; run_attempt: number; repository: Repository; head_sha: string;
  path: string; status: string; conclusion: string | null; event: string;
  pull_requests?: PullRequest[]; referenced_workflows: Reference[];
  head_commit: {id: string}; head_branch: string;
};
type PackageArtifact = {
  id: GitHubId; name: string; expired: boolean; digest: string;
  workflow_run: {id: GitHubId; head_sha: string; repository_id: GitHubId; head_repository_id: GitHubId};
};
type JobConclusion = {status: string; conclusion: string | null};
type ProducerJob = JobConclusion & {
  id: GitHubId; name: string; run_id: GitHubId; run_attempt: number; head_sha: string;
  steps?: (JobConclusion & {name: string})[];
};
type GitHubComparison = {
  html_url: string; status: string; behind_by: number; base_commit: CommitRef;
  merge_base_commit: CommitRef; total_commits: number; ahead_by: number; commits: CommitRef[];
};
type OriginalWorkflow = {
  runId: string; runAttempt: string; sourceSha: string; ref: string;
  event: {repository: Repository; number: number; pull_request: PullRequest};
};
type Selection = {
  repository: string; sourceSha: string; runId: GitHubId; artifactId: GitHubId;
  producerJob?: string; adapter?: 'node' | 'native' | 'python'; nativeApproval?: boolean;
  buildSourceSha?: string; originalWorkflow?: OriginalWorkflow;
};
type ProducerInputs = Selection & {artifact: PackageArtifact; run: SourceRun; jobs: ProducerJob[]};
type BuildCommit = CommitRef & {tree: CommitRef; parents: CommitRef[]};
type BuildSourceInputs = ProducerInputs & {
  manifest: {sourceSha: string}; manifestSha256: string; headCommit: BuildCommit; sourceCommit: BuildCommit;
  diagnosticHeadComparison?: GitHubComparison | undefined;
  baseAdvanceComparisons?: {eventBaseToActualBase: GitHubComparison; actualBaseToHead?: GitHubComparison | undefined} | undefined;
};
type InspectionInputs = Selection & {token: string; packages?: string; nativePackages?: string; diagnosticArchive?: string;
  requireVerifiedSource?: true; requireFixedSource?: true};
type Purpose = 'acceptance' | typeof nativeCpuPurpose;

const positiveId = (value: unknown) => /^[1-9][0-9]*$/u.test(String(value ?? ''));

type PriorityProducerSelection = {
  repository: unknown;
  sourceSha: unknown;
  eventHeadSha: unknown;
  runId: unknown;
  artifactId: unknown;
  producerJob?: unknown;
};

export function bindPriorityProducerLineage(adapter: 'node' | 'python', producerValue: unknown,
  sourceValue: unknown, selection: PriorityProducerSelection) {
  assert(producerValue && typeof producerValue === 'object' && !Array.isArray(producerValue),
    'Missing original priority package producer');
  assert(sourceValue && typeof sourceValue === 'object' && !Array.isArray(sourceValue),
    'Missing original priority build source');
  const producer = producerValue as Record<string, unknown>, source = sourceValue as Record<string, unknown>;
  assert(typeof selection.repository === 'string' && /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u.test(selection.repository),
    'Exact priority repository required');
  assert(typeof selection.sourceSha === 'string' && /^[a-f0-9]{40}$/u.test(selection.sourceSha),
    'Exact priority build source required');
  assert(typeof selection.eventHeadSha === 'string' && /^[a-f0-9]{40}$/u.test(selection.eventHeadSha),
    'Exact priority event head required');
  assert(typeof selection.runId === 'string' && positiveId(selection.runId) &&
    typeof selection.artifactId === 'string' && positiveId(selection.artifactId),
    'Exact selected priority producer run and artifact required');
  assert.equal(source.sourceSha, selection.sourceSha, 'Foreign priority package build source');
  assert(typeof source.sourceTreeSha === 'string' && /^[a-f0-9]{40}$/u.test(source.sourceTreeSha),
    'Missing original priority package source tree');
  for (const field of ['repository', 'eventHeadSha', 'runId', 'artifactId'] as const)
    assert.equal(producer[field], selection[field], 'Foreign selected priority producer ' + field);
  for (const field of ['repository', 'eventHeadSha', 'runId', 'artifactId', 'attempt',
    'producerJobId', 'artifactName', 'artifactDigest', 'adapter', 'producerJob'] as const)
    assert.equal(source[field], producer[field], 'Priority source and producer differ in ' + field);
  const jobId = producer.producerJobId;
  assert(typeof producer.attempt === 'number' && Number.isSafeInteger(producer.attempt) && producer.attempt > 0 &&
    (typeof jobId === 'string' || typeof jobId === 'number' && Number.isSafeInteger(jobId)) && positiveId(jobId),
    'Missing original priority producer attempt or job');
  assert(typeof producer.artifactDigest === 'string' && /^sha256:[a-f0-9]{64}$/u.test(producer.artifactDigest),
    'Missing original priority producer artifact digest');
  assert(typeof source.manifestSha256 === 'string' && /^[a-f0-9]{64}$/u.test(source.manifestSha256),
    'Missing original priority package manifest digest');

  if (adapter === 'node') {
    assert.equal(producer.adapter, undefined, 'Expected the original Client package producer');
    assert.equal(producer.producerJob, undefined, 'Expected the original Client package job selection');
    assert.equal(source.manifestFile, 'packed-client-packages.json');
    assert.equal(producer.artifactName, `actql-client-packages-${selection.runId}-${producer.attempt}-${selection.sourceSha}`,
      'Foreign original Node priority artifact name');
    return;
  }
  assert.equal(producer.adapter, 'python', 'Expected the original Python wheel producer');
  assert(typeof selection.producerJob === 'string' && selection.producerJob.length > 0,
    'Exact selected Python priority producer job required');
  assert.equal(producer.producerJob, selection.producerJob, 'Foreign selected Python priority producer job');
  assert.equal(source.manifestFile, 'cohort.json');
  const platform = (['linux-x64', 'darwin-arm64'] as const).find(candidate =>
    producer.artifactName === `python-wheel-acceptance-${candidate}-${selection.runId}-${producer.attempt}`);
  assert(platform, 'Foreign original Python priority artifact name');
  return platform;
}

// The original run records the PR identity and workflow checkout. Git tree and
// parent verification still follow after the downloaded manifest is admitted.
function originalPerformanceMerge(repository: string, eventHeadSha: string, buildSourceSha: string,
    run: SourceRun, diagnosticHeadComparison?: GitHubComparison) {
  assert.equal(run.event, 'pull_request', 'Only the original PR merge may differ from its event head');
  assert.equal(run.pull_requests!.length, 1);
  const pr = run.pull_requests![0]!;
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
  artifact, run, jobs, buildSourceSha}: ProducerInputs) {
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
  const producer = producers[0]!;
  assert.equal(producer.status, 'completed');
  assert.equal(producer.conclusion, 'success');
  assert.equal(producer.head_sha, sourceSha);
  assert(positiveId(producer.id));
  assert.equal(String(producer.run_id), String(runId));
  assert.equal(producer.run_attempt, run.run_attempt);
  return {repository, eventHeadSha: sourceSha, artifactDigest: artifact.digest, runId: String(runId), artifactId: String(artifactId),
    attempt: run.run_attempt, producerJobId: producer.id, artifactName: artifact.name,
    qualification: 'Successful package producer only; other source-run failures remain failures.'};
}

const nativeCpuProducerSteps = [
  'Produce normal selected Linux Local artifact',
  'Require Local payload in the selected npm cohort',
  'Require actual bounded Crypto allocator conformance',
];

export function validatePerformanceProcessPackageProducer(options: ProducerInputs) {
  return validateProcessPackageProducer(options, 'acceptance');
}

// A named diagnostic entrance, never an option understood by formal acceptance.
export function validateNativeApprovalDiagnosticProducer(options: ProducerInputs) {
  return validateProcessPackageProducer({...options, nativeApproval: true}, nativeCpuPurpose);
}

function validateProcessPackageProducer(options: ProducerInputs, purpose: Purpose) {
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
  const job = selected[0]!;
  assert.equal(job.status, 'completed');
  if (purpose === nativeCpuPurpose) {
    assert(['success', 'failure'].includes(job.conclusion!), 'Diagnostic producer did not complete normally');
    for (const name of nativeCpuProducerSteps) {
      const steps = job.steps?.filter(step => step.name === name);
      assert.equal(steps?.length, 1, `One original successful producer step required: ${name}`);
      assert.equal(steps![0]!.status, 'completed'); assert.equal(steps![0]!.conclusion, 'success');
    }
  } else assert.equal(job.conclusion, 'success');
  assert.equal(job.head_sha, sourceSha);
  assert(positiveId(job.id));
  assert.equal(String(job.run_id), String(runId));
  assert.equal(job.run_attempt, run.run_attempt);
  if (nativeApproval) assert.equal(artifact.name, `native-cli-linux-local-${runId}-${run.run_attempt}`);
  return {repository, eventHeadSha: sourceSha, artifactDigest: artifact.digest,
    ...(nativeApproval ? {sourceRunStatus: run.status, sourceRunConclusion: run.conclusion} : {}), adapter,
    runId: String(runId), artifactId: String(artifactId),
    attempt: run.run_attempt, producerJobId: job.id, artifactName: artifact.name,
    ...(adapter === 'python' ? {producerJob: job.name} : {}),
    ...(purpose === nativeCpuPurpose ? {purpose, diagnosticOnly: true, acceptanceEligible: false,
      producerJobConclusion: job.conclusion,
      producerSteps: [...nativeCpuProducerSteps]}
      : nativeApproval ? {purpose: 'native-approval-acceptance', acceptanceEligible: true,
        producerJobConclusion: job.conclusion} : {}),
    qualification: purpose === nativeCpuPurpose
      ? 'CPU diagnosis only; original producer and source-run failures remain failures; never acceptance evidence.'
      : nativeApproval
      ? 'Successful original Native package job only; final source-run CI acceptance remains separate.'
      : 'Original same-run artifact and selected package job only; installed payload and performance checks remain required.'};
}

export function validatePerformanceBuildSource(options: BuildSourceInputs) {
  return validateBuildSource(options, 'acceptance');
}

export function validateNativeApprovalDiagnosticSource(options: BuildSourceInputs) {
  return validateBuildSource({...options, nativeApproval: true}, nativeCpuPurpose);
}

// This is the original same-run event binding, shared by the pure guard and
// its metadata reader. A refreshed REST base never replaces the event tuple.
function originalNativeApprovalWorkflow(options: Selection, run: SourceRun, pr: PullRequest,
    eventHeadSha: string, sourceSha: string, purpose: Purpose) {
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

function assertBoundedGitAncestry(repository: string, base: string, head: string, comparison?: GitHubComparison) {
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

function validateBuildSource(options: BuildSourceInputs, purpose: Purpose) {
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

export function validateNativeApprovalSource(options: BuildSourceInputs) {
  return validatePerformanceBuildSource({...options, nativeApproval: true});
}

export async function inspectPerformancePackageProducer(options: InspectionInputs, fetchMetadata = fetch) {
  return inspectPackageProducer(options, fetchMetadata, 'acceptance');
}

export async function inspectNativeApprovalDiagnosticProducer(options: InspectionInputs, fetchMetadata = fetch) {
  return inspectPackageProducer({...options, nativeApproval: true}, fetchMetadata, nativeCpuPurpose);
}

async function inspectPackageProducer(options: InspectionInputs, fetchMetadata: typeof fetch, purpose: Purpose) {
  const {repository, runId, artifactId, token} = options;
  assert.match(repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u);
  assert(positiveId(runId) && positiveId(artifactId), 'Missing original package artifact');
  assert.equal(typeof token, 'string'); assert(token.length > 0);
  async function get<Value>(path: string): Promise<Value> {
    const response = await fetchMetadata(`https://api.github.com/repos/${repository}/${path}`, {
      headers: {Accept: 'application/vnd.github+json', Authorization: `Bearer ${token}`,
        'X-GitHub-Api-Version': '2022-11-28'}, signal: AbortSignal.timeout(30_000), redirect: 'error',
    });
    assert.equal(response.ok, true, `Cannot read original package metadata: ${response.status}`);
    const text = await response.text(); assert(Buffer.byteLength(text) <= 8 * 1024 ** 2);
    return JSON.parse(text);
  }
  const run = await get<SourceRun>(`actions/runs/${runId}`);
  if (options.requireFixedSource === true) {
    assert(['push', 'schedule', 'workflow_dispatch'].includes(run.event),
      'Ordinary release wheels must come from CI on the fixed source ref');
  }
  const artifact = await get<PackageArtifact>(`actions/artifacts/${artifactId}`);
  const jobs: ProducerJob[] = [];
  let complete = false;
  for (let page = 1; page <= 10; page++) {
    const result = await get<{jobs: ProducerJob[]; total_count: number}>(`actions/runs/${runId}/attempts/${run.run_attempt}/jobs?per_page=100&page=${page}`);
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
    const bytes = await readFile(join(options.packages ?? options.nativePackages!, manifestFile));
    assert(bytes.length <= 8 * 1024 ** 2, 'Package manifest exceeds bounded input');
    const original = JSON.parse(bytes as unknown as string) as {
      revision: string; source_sha: string; tarballs: Record<string, string>;
    };
    let manifest;
    if (adapter === 'native') {
      const {admitNativeReleaseManifest} = await import('./native-cli-release.mjs');
      manifest = admitNativeReleaseManifest(original as unknown as Parameters<typeof admitNativeReleaseManifest>[0]);
    } else if (adapter === 'node') {
      assert.deepEqual(Object.keys(original).sort(), ['revision', 'tarballs']);
      assert.deepEqual(Object.keys(original.tarballs).sort(), [...CLIENT_PACKAGES].sort());
      for (const digest of Object.values(original.tarballs)) assert.match(digest, /^[a-f0-9]{64}$/u);
      manifest = {sourceSha: original.revision};
    } else manifest = {sourceSha: original.source_sha};
    assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
    const headCommit = await get<BuildCommit>(`git/commits/${options.sourceSha}`);
    const sourceCommit = manifest.sourceSha === options.sourceSha ? headCommit
      : await get<BuildCommit>(`git/commits/${manifest.sourceSha}`);
    let diagnosticHeadComparison;
    if (purpose === nativeCpuPurpose && manifest.sourceSha !== options.sourceSha
      && run.pull_requests?.length === 1 && run.pull_requests[0]!.head.sha !== options.sourceSha) {
      assert.match(options.sourceSha, /^[a-f0-9]{40}$/u);
      const currentHead = run.pull_requests[0]!.head.sha; assert.match(currentHead, /^[a-f0-9]{40}$/u);
      diagnosticHeadComparison = await get<GitHubComparison>(`compare/${options.sourceSha}...${currentHead}?per_page=100&page=1`);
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
          eventBaseToActualBase: await get<GitHubComparison>(`compare/${original.eventBaseSha}...${actualBase}?per_page=100&page=1`),
          actualBaseToHead: actualBase === options.sourceSha ? undefined
            : await get<GitHubComparison>(`compare/${actualBase}...${options.sourceSha}?per_page=100&page=1`),
        };
      }
    }
    const binding: ReturnType<typeof validateBuildSource> & {manifestFile: string; archiveSha256?: string} =
      {...validateBuildSource({...options, run, artifact, jobs, manifest, diagnosticHeadComparison,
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
  if (options.requireVerifiedSource === true) {
    const commit = await get<{sha: string; verification: {verified: boolean}}>(`git/commits/${options.sourceSha}`);
    assert.equal(commit.sha, options.sourceSha, 'Foreign original package source commit');
    assert.equal(commit.verification.verified, true, 'Expected a verified signature for the original package source');
    return {...producer, sourceSignatureVerified: true};
  }
  return producer;
}
