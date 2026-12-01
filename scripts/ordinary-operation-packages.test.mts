import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {createHash} from 'node:crypto';
import {execFileSync, spawnSync} from 'node:child_process';
import {chmod, cp, mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {inventory as verificationInventory} from './verification-actions.mjs';
import {storedZip} from './fixtures/ci-artifact-zip.mjs';
import {assertNativeApprovalAcceptanceBinding} from './native-approval-performance.mjs';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';
import {validatePerformancePackageProducer, inspectPerformancePackageProducer,
  prepareOrdinaryPerformanceConsumer, combineOrdinaryPerformanceMeasurements,
  validatePerformanceProcessPackageProducer, prepareOrdinaryNativePerformanceConsumer,
  validateNativeApprovalSource, validatePerformanceBuildSource, validateNativeApprovalDiagnosticProducer,
  validateNativeApprovalDiagnosticSource, inspectNativeApprovalDiagnosticProducer, extractNativeApprovalDiagnosticArtifact} from './ordinary-operation-packages.mjs';
import {admitOrdinaryPythonWheelPair, readFixedSQLiteComparison, selectOriginalPythonWheelMember} from './ordinary-operation-packages.mjs';
import {nodeOperationProtocol, nodePriorityProtocol, nodeWarmSmallQueryFixtures} from './benchmark-node-operations.mjs';
import {assessPerformanceEvidence, calibrateSqliteComparisonProfile} from './operation-performance.mjs';
import {syntheticSQLiteBaseline, syntheticResultStorageControl} from './fixtures/operation-performance-comparison.mjs';

type WorkflowStep = {id?: string; name?: string; uses?: string; run?: string; if?: string; with?: Record<string, string>;
  env?: NodeJS.ProcessEnv; 'continue-on-error'?: boolean; 'timeout-minutes'?: number};
type WorkflowJob = {if?: string; name?: string; uses?: string; needs?: string[]; with?: Record<string, string>;
  permissions?: Record<string, string>; env?: NodeJS.ProcessEnv; outputs?: Record<string, string>;
  'runs-on'?: string | string[]; 'timeout-minutes'?: number; 'continue-on-error'?: boolean;
  strategy?: {matrix: {operation: string[]}; 'fail-fast'?: boolean}; steps: WorkflowStep[]};
type WorkflowTrigger = {inputs: Record<string, {default?: unknown; required?: boolean}>};
type Workflow = {jobs: Record<string, WorkflowJob>; on?: Record<string, WorkflowTrigger>; permissions?: Record<string, string>};
type MetadataFetcher = NonNullable<Parameters<typeof inspectPerformancePackageProducer>[1]>;
type FixtureBuild = Parameters<typeof validatePerformanceBuildSource>[0];
type ProducerInput = Parameters<typeof validatePerformancePackageProducer>[0];
type PackageProducer = ProducerInput & {runId: string; artifactId: string};
type ComparisonInput = NonNullable<FixtureBuild['diagnosticHeadComparison']>;
type NativeEvidence = ReturnType<typeof validateNativeApprovalSource> & {
  purpose?: string; diagnosticOnly?: boolean; acceptanceEligible?: boolean;
  sourceRunStatus?: string; sourceRunConclusion?: string | null; producerJobConclusion?: string;
};
type InspectionEvidence = NativeEvidence & {manifestFile: string; archiveSha256?: string};
type InspectionInput = Parameters<typeof inspectPerformancePackageProducer>[0];
type WorkflowOutput = {condition: {step?: string; continueOnError?: boolean}};
type MutableQuery = {-readonly [K in keyof typeof nodeWarmSmallQueryFixtures[number]]: typeof nodeWarmSmallQueryFixtures[number][K]};
type WheelSelection = Parameters<typeof admitOrdinaryPythonWheelPair>[0]['selection'];
type WheelMember = ReturnType<typeof selectOriginalPythonWheelMember>;
type FixtureProducer = ReturnType<typeof provenance>;
type NativeFixtureProducer = ReturnType<typeof nativeApprovalProvenance>;
type ComparisonProof = {html_url: string; status: string; behind_by: number; ahead_by: number;
  total_commits: number; base_commit: {sha: string}; merge_base_commit: {sha: string}; commits: {sha: string}[]};
type EventFixture = NonNullable<FixtureBuild['originalWorkflow']>;
type FixturePull = {number: number; url?: string; base: {sha: string; repo: {id: number}; ref?: string};
  head: {sha: string; repo: {id: number}; ref?: string}};
type JobMetadata = {id: number; run_id: number; run_attempt: number; name: string; status: string;
  conclusion: string; head_sha: string; steps?: {name: string; status: string; conclusion: string | null}[]};
type ReleaseAdapter = 'node' | 'native' | 'python';

const sha = 'a'.repeat(40), hash = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest('hex');
function provenance() {
  return {repository: 'actql/actql', sourceSha: sha, runId: '17', artifactId: '23',
    run: {id: 17, run_attempt: 2, repository: {id: 11, full_name: 'actql/actql'},
      head_sha: sha, path: '.github/workflows/ci.yml', status: 'completed', conclusion: 'failure'} as {
        id: number; run_attempt: number; repository: {id: number; full_name: string}; head_sha: string; path: string;
        status: string; conclusion: string | null; event?: string; pull_requests?: FixturePull[];
        referenced_workflows?: {path: string; sha: string; ref: string}[]; head_commit?: {id: string}; head_branch?: string;
      },
    artifact: {id: 23, expired: false, digest: 'sha256:' + 'e'.repeat(64), name: `actql-client-packages-17-2-${sha}`,
      workflow_run: {id: 17, head_sha: sha, repository_id: 11, head_repository_id: 11}},
    jobs: [{id: 41, run_id: 17, run_attempt: 2, name: 'client-packages', status: 'completed', conclusion: 'success', head_sha: sha}] as JobMetadata[]} as PackageProducer;
}

test('reuse authenticates one successful original package job without relabeling its other failed jobs', () => {
  const result = validatePerformancePackageProducer(provenance());
  assert.equal(result.producerJobId, 41); assert.equal(result.attempt, 2);
  assert.match(result.qualification, /other source-run failures remain failures/u);
});
test('missing, foreign, expired, incomplete and duplicate producers cannot select an artifact', () => {
  for (const mutate of [(p: FixtureProducer) => {p.artifactId = '';}, (p: FixtureProducer) => {p.runId = '17,18';},
    (p: FixtureProducer) => {p.run.repository.full_name = 'foreign/repo';}, (p: FixtureProducer) => {p.run.head_sha = 'b'.repeat(40);},
    (p: FixtureProducer) => {p.run.path = '.github/workflows/unrelated.yml';}, (p: FixtureProducer) => {p.run.status = 'in_progress';},
    (p: FixtureProducer) => {p.artifact.expired = true;}, (p: FixtureProducer) => {p.artifact.workflow_run.id = 18;},
    (p: FixtureProducer) => {p.artifact.workflow_run.head_sha = 'b'.repeat(40);}, (p: FixtureProducer) => {p.artifact.name = `actql-client-packages-17-1-${sha}`;},
    (p: FixtureProducer) => {p.jobs[0].conclusion = 'failure';}, (p: FixtureProducer) => {p.jobs.push({...p.jobs[0], id: 42});},
    (p: FixtureProducer) => {p.jobs[0].head_sha = 'b'.repeat(40);}, (p: FixtureProducer) => {p.jobs = [];},
  ]) { const p = provenance(); mutate(p); assert.throws(() => validatePerformancePackageProducer(p)); }
});
test('metadata lookup reads the original attempt and complete job pages', async () => {
  const p = provenance(), calls: string[] = [];
  const result = await inspectPerformancePackageProducer({...p, token: 'test-only'}, async (url, options) => {
    calls.push(url); assert.equal(options.redirect, 'error');
    const value = url.endsWith('/runs/17') ? p.run : url.endsWith('/artifacts/23') ? p.artifact
      : url.endsWith('page=1') ? {total_count: 2, jobs: [{id: 7, name: 'lint'}]}
      : {total_count: 2, jobs: p.jobs};
    return {ok: true, text: async () => JSON.stringify(value)} as Awaited<ReturnType<MetadataFetcher>>;
  });
  assert.equal(result.producerJobId, 41);
  assert(calls[2].includes('/runs/17/attempts/2/jobs?'));
  assert.equal(calls.length, 4);
});
test('metadata failure never falls back to an unverified artifact or package producer', async () => {
  await assert.rejects(inspectPerformancePackageProducer({...provenance(), token: 'test-only'},
    async () => ({ok: false, status: 404}) as Awaited<ReturnType<MetadataFetcher>>), /Cannot read original package metadata/u);
});

function ordinaryPairFixture() {
  const {run, artifact, jobs, sourceSha, repository} = provenance();
  run.event = 'workflow_dispatch';
  const names = ['linux-x64', 'darwin-arm64'];
  const commit = {sha: sourceSha, tree: {sha: 'b'.repeat(40)}, verification: {verified: true, reason: 'valid'}};
  const steps = ['Build normal wheels and accept fresh installed Python consumers',
    'Accept the minimum Python version from the same normal wheels', 'Accept the latest Python version from the same normal wheels',
    'Record acceptance of this source and wheel platform', 'Preserve wheel acceptance and step timing diagnostics']
    .map(name => ({name, status: 'completed', conclusion: 'success'}));
  const pairJobs = names.map((name, index) => ({...jobs[0], id: 41 + index,
    name: `python-wheels (${name}, fixture)`, steps: structuredClone(steps)}));
  const archives = names.map((name, index) => ({...artifact, id: 23 + index,
    name: `python-wheel-acceptance-${name}-17-2`, digest: 'sha256:' + String(index).repeat(64)}));
  const selection = {runId: '17', attempt: '2', ...Object.fromEntries(names.map((name, index) =>
    [name, {artifactId: String(archives[index].id), producerJob: pairJobs[index].name}]))} as WheelSelection;
  const packageRequest = {sourceSha, repository, selection, token: 'fixture-only'};
  const fetchMetadata: MetadataFetcher = async (url, options) => {
    assert.equal(options.redirect, 'error');
    const values = {'actions/runs/17': run, 'actions/artifacts/23': archives[0], 'actions/artifacts/24': archives[1],
      'actions/runs/17/attempts/2/jobs?per_page=100&page=1': {total_count: 2, jobs: pairJobs},
      [`git/commits/${sourceSha}`]: commit};
    const path = url.split('/repos/actql/actql/')[1];
    assert(Object.hasOwn(values, path), url);
    return {ok: true, text: async () => JSON.stringify(values[path])} as Awaited<ReturnType<MetadataFetcher>>;
  };
  return {run, archives, pairJobs, commit, packageRequest, fetchMetadata};
}

test('ordinary Python wheel pair authenticates both original jobs and exactly the same signed tree', async () => {
  const fixture = ordinaryPairFixture();
  const result = await admitOrdinaryPythonWheelPair(fixture.packageRequest, fixture.fetchMetadata);
  assert.equal(result.sourceSha, fixture.commit.sha);
  assert.equal(result.attempt, '2');
  assert.deepEqual(result.producers.map(row => [row.platform, row.producerJobId, row.artifactId, row.sourceTreeSha, (row as typeof row & Pick<WheelMember, 'sourceSignatureVerified'>).sourceSignatureVerified]),
    [['linux-x64', 41, '23', fixture.commit.tree.sha, true], ['darwin-arm64', 42, '24', fixture.commit.tree.sha, true]]);
});

test('ordinary Python wheel pair extraction rechecks pinned bytes and both original producers', async () => {
  const fixture = ordinaryPairFixture();
  const pair = await admitOrdinaryPythonWheelPair(fixture.packageRequest, fixture.fetchMetadata);
  const bytes = Buffer.from(JSON.stringify(pair));
  const sha = (input: Uint8Array) => createHash('sha256').update(input).digest('hex');
  for (const producer of pair.producers) {
    assert.deepEqual(selectOriginalPythonWheelMember(bytes, sha(bytes), pair.sourceSha, producer.platform), producer);
  }
  const selectLinux = (input: Uint8Array, pin = sha(input)) =>
    selectOriginalPythonWheelMember(input, pin, pair.sourceSha, 'linux-x64');
  assert.throws(() => selectLinux(Buffer.concat([bytes, Buffer.from('\n')]), sha(bytes)),
    /Foreign authenticated Python wheel selection bytes/u);
  assert.throws(() => selectLinux(bytes, ''), /Expected authenticated ordinary wheel selection digest/u);
  for (const [mutate, error] of [
    [sibling => {sibling.sourceTreeSha = 'c'.repeat(40);}, /source trees differ/u],
    [sibling => {sibling.eventHeadSha = 'c'.repeat(40);}, /Foreign signed ordinary wheel source/u],
    [sibling => {sibling.artifactId = pair.producers[0].artifactId;}, /reused a producer or archive/u],
    [sibling => {sibling.producerJobId = pair.producers[0].producerJobId;}, /reused a producer or archive/u],
    [sibling => {sibling.attempt = 1;}, /Foreign ordinary wheel attempt/u],
    [sibling => {(sibling as Omit<WheelMember, 'sourceSignatureVerified'> & {sourceSignatureVerified: boolean}).sourceSignatureVerified = false;}, /Expected signed ordinary wheel source/u],
  ] satisfies [(sibling: WheelMember) => void, RegExp][]) {
    const changed = structuredClone(pair);
    mutate(changed.producers[1] as unknown as WheelMember);
    assert.throws(() => selectLinux(Buffer.from(JSON.stringify(changed))), error);
  }
});

test('ordinary Python wheel pair refuses wrong owner, run, platform, source and acceptance before archive use', async () => {
  for (const mutate of [
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.packageRequest.selection.attempt = '1';},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.run.event = 'pull_request';},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.run.head_sha = 'f'.repeat(40);},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.archives[1].name = f.archives[0].name;},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.archives[1].digest = f.archives[0].digest;},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.archives[1].workflow_run.repository_id += 1;},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.packageRequest.selection['darwin-arm64'].artifactId = '23';},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.packageRequest.selection['darwin-arm64'].producerJob = f.pairJobs[0].name;},
    (f: ReturnType<typeof ordinaryPairFixture>) => {delete (f.packageRequest.selection as Partial<WheelSelection>)['darwin-arm64'];},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.pairJobs[1].id = f.pairJobs[0].id;},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.pairJobs[1].conclusion = 'failure';},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.pairJobs[1].steps[1].conclusion = 'skipped';},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.pairJobs[1].steps.pop();},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.commit.sha = 'c'.repeat(40);},
    (f: ReturnType<typeof ordinaryPairFixture>) => {f.commit.verification.verified = false;},
  ]) {
    const fixture = ordinaryPairFixture();
    mutate(fixture);
    await assert.rejects(admitOrdinaryPythonWheelPair(fixture.packageRequest, fixture.fetchMetadata));
  }
});

test('ordinary process artifacts bind the actual source run and selected successful job', () => {
  for (const adapter of ['native', 'python'] as const) {
    const input = () => ({...provenance(), adapter, producerJob: 'client-packages'}) as PackageProducer;
    const result = validatePerformanceProcessPackageProducer(input());
    assert.equal(result.adapter, adapter); assert.equal(result.producerJobId, 41);
    for (const mutate of [(p: ReturnType<typeof input>) => {p.producerJob = '';}, (p: ReturnType<typeof input>) => {p.producerJob = 'missing';},
      (p: ReturnType<typeof input>) => {p.run.head_sha = 'b'.repeat(40);}, (p: ReturnType<typeof input>) => {p.artifact.workflow_run.id = 19;},
      (p: ReturnType<typeof input>) => {p.artifact.workflow_run.head_sha = 'b'.repeat(40);}, (p: ReturnType<typeof input>) => {p.artifact.expired = true;},
      (p: ReturnType<typeof input>) => {p.jobs[0].conclusion = 'failure';}, (p: ReturnType<typeof input>) => {p.jobs.push({...p.jobs[0]});},
      (p: ReturnType<typeof input>) => {p.run.status = 'in_progress';}, (p: ReturnType<typeof input>) => {p.artifactId = '';}, (p: ReturnType<typeof input>) => {p.adapter = 'node';}]) {
      const p = input(); mutate(p); assert.throws(() => validatePerformanceProcessPackageProducer(p));
    }
  }
});

function nativeApprovalProvenance({merge = false} = {}) {
  const p = {...provenance(), adapter: 'native' as ReleaseAdapter, producerJob: 'native-cli-linux-local', nativeApproval: true};
  const base = 'b'.repeat(40), built = merge ? 'c'.repeat(40) : sha, tree = 'd'.repeat(40);
  Object.assign(p.run, {event: 'pull_request', status: 'in_progress', conclusion: null,
    repository: {id: 11, full_name: p.repository},
    pull_requests: [{number: 5, base: {sha: base, repo: {id: 11}}, head: {sha, repo: {id: 11}}}],
    referenced_workflows: [{path: `${p.repository}/.github/workflows/performance-matrix.yml@${built}`,
      sha: built, ref: 'refs/pull/5/merge'}]});
  p.artifact.name = 'native-cli-linux-local-17-2'; p.artifact.digest = 'sha256:' + 'e'.repeat(64);
  Object.assign(p.artifact.workflow_run, {repository_id: 11, head_repository_id: 11});
  Object.assign(p.jobs[0], {name: p.producerJob, run_id: 17, run_attempt: 2});
  const manifest = {version: 'actql-native-cli-release/0.1', sourceSha: built,
    preparedAt: '2000-01-01T00:00:00Z', recipeSha256: 'f'.repeat(64),
    cohort: {packageVersion: '0.1.0', registry: 'https://registry.npmjs.org/', access: 'public', tag: 'candidate-synthetic'},
    platforms: {'linux-x64-glibc': {}}, artifacts: [{platform: 'linux-x64-glibc'}],
    packages: [{name: '@actql/cli-linux-x64-glibc'}, {name: 'actql'}]};
  return {...p, manifest, manifestSha256: hash(JSON.stringify(manifest)),
    headCommit: {sha, tree: {sha: tree}, parents: [{sha: base}]},
    sourceCommit: {sha: built, tree: {sha: tree}, parents: merge ? [{sha: base}, {sha}] : [{sha: base}]}} as
    PackageProducer & {adapter: ReleaseAdapter; producerJob: string; nativeApproval: boolean;
      manifest: typeof manifest; manifestSha256: string; headCommit: FixtureBuild['headCommit'];
      sourceCommit: FixtureBuild['sourceCommit']; originalWorkflow?: EventFixture;
      diagnosticHeadComparison?: ComparisonInput;
      baseAdvanceComparisons?: NonNullable<FixtureBuild['baseAdvanceComparisons']>};
}

function ordinaryBuildProvenance(adapter: ReleaseAdapter, merge = true) {
  const p = nativeApprovalProvenance({merge});
  Object.assign(p, {adapter, nativeApproval: false, producerJob: adapter === 'node' ? 'client-packages' : `normal-${adapter}`});
  Object.assign(p.run, {status: 'completed', conclusion: 'failure'});
  p.jobs[0].name = p.producerJob;
  p.artifact.name = adapter === 'node' ? `actql-client-packages-17-2-${p.manifest.sourceSha}` : `${adapter}-packages-17-2`;
  return p;
}

test('every ordinary adapter separates the reviewed head from its authenticated exact build source', () => {
  for (const adapter of ['node', 'native', 'python'] as const) for (const merge of [false, true]) {
    const p = ordinaryBuildProvenance(adapter, merge), original = structuredClone(p);
    const actual = validatePerformanceBuildSource(p);
    assert.equal(actual.sourceSha, p.manifest.sourceSha); assert.equal(actual.eventHeadSha, sha);
    assert.equal(actual.manifestSha256, p.manifestSha256); assert.equal(actual.artifactDigest, p.artifact.digest);
    assert.equal(actual.relation, merge ? 'pull-request-merge' : 'same-head');
    assert.deepEqual(p, original);
    if (adapter === 'node') {
      assert.equal(p.artifact.name, `actql-client-packages-17-2-${p.manifest.sourceSha}`);
      const changed = structuredClone(p); changed.artifact.name = `actql-client-packages-17-2-${'f'.repeat(40)}`;
      assert.throws(() => validatePerformanceBuildSource(changed), 'Archive name must bind the exact manifest build');
      assert.throws(() => validatePerformancePackageProducer(changed), 'Unrecorded archive source refuses before download');
    }
    for (const mutate of [(value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.status = 'in_progress', (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.id++,
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.repository.id++, (value: ReturnType<typeof ordinaryBuildProvenance>) => value.artifact.id++, (value: ReturnType<typeof ordinaryBuildProvenance>) => value.artifact.digest = '',
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.artifact.workflow_run.id++, (value: ReturnType<typeof ordinaryBuildProvenance>) => value.artifact.workflow_run.head_repository_id++,
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.artifact.workflow_run.head_sha = 'f'.repeat(40), (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.run_attempt++,
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.jobs[0].run_id++, (value: ReturnType<typeof ordinaryBuildProvenance>) => value.jobs[0].run_attempt++,
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.jobs[0].conclusion = 'failure', (value: ReturnType<typeof ordinaryBuildProvenance>) => value.jobs = [],
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.sourceCommit.tree.sha = 'f'.repeat(40), (value: ReturnType<typeof ordinaryBuildProvenance>) => value.manifest.sourceSha = 'f'.repeat(40)]) {
      const changed = structuredClone(p); mutate(changed);
      assert.throws(() => validatePerformanceBuildSource(changed), adapter);
    }
    if (merge) for (const mutate of [(value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.event = 'push', (value: ReturnType<typeof ordinaryBuildProvenance>) => value.sourceCommit.parents.reverse(),
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.pull_requests[0].base.repo.id++, (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.pull_requests[0].head.sha = 'f'.repeat(40),
      (value: ReturnType<typeof ordinaryBuildProvenance>) => value.run.referenced_workflows = []]) {
      const changed = structuredClone(p); mutate(changed); assert.throws(() => validatePerformanceBuildSource(changed));
    }
  }
});

test('ordinary source inspection binds each original manifest bytes before exact Git correspondence', async t => {
  const root = await mkdtemp(join(tmpdir(), 'ordinary-build-source-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  for (const adapter of ['node', 'native', 'python'] as const) {
    const packages = join(root, adapter); await mkdir(packages);
    const p = ordinaryBuildProvenance(adapter), calls: string[] = [];
    const file = {node: 'packed-client-packages.json', native: 'release.json', python: 'cohort.json'}[adapter];
    const manifest = adapter === 'native' ? p.manifest : adapter === 'python' ? {source_sha: p.manifest.sourceSha}
      : {revision: p.manifest.sourceSha, tarballs: Object.fromEntries(CLIENT_PACKAGES.map(name => [name, 'e'.repeat(64)]))};
    const bytes = JSON.stringify(manifest); await writeFile(join(packages, file), bytes);
    const fetchMetadata: MetadataFetcher = async url => {
      calls.push(url);
      const value = url.endsWith('/runs/17') ? p.run : url.endsWith('/artifacts/23') ? p.artifact
        : url.includes('/jobs?') ? {total_count: 1, jobs: p.jobs}
        : url.endsWith('/' + sha) ? p.headCommit : p.sourceCommit;
      return {ok: true, text: async () => JSON.stringify(value)} as Awaited<ReturnType<MetadataFetcher>>;
    };
    const inspect = () => inspectPerformancePackageProducer({...p, packages, token: 'test-only'}, fetchMetadata);
    const result = await inspect() as InspectionEvidence;
    assert.equal(result.sourceSha, p.sourceCommit.sha); assert.equal(result.manifestSha256, hash(bytes));
    assert.equal(result.manifestFile, file); assert.equal(result.eventHeadSha, sha);
    assert.equal(calls.filter(url => url.includes('/git/commits/')).length, 2);
    await writeFile(join(packages, file), JSON.stringify({...manifest,
      [adapter === 'node' ? 'revision' : adapter === 'python' ? 'source_sha' : 'sourceSha']: 'f'.repeat(40)}));
    await assert.rejects(inspect());
    await writeFile(join(packages, file), bytes); p.jobs = []; calls.length = 0;
    await assert.rejects(inspect());
    assert(!calls.some(url => url.includes('/git/commits/')), 'Missing producer cannot select any build source');
  }
});

test('all ordinary adapter jobs check out their real build and recheck original manifest bytes before any execution', async t => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const root = await mkdtemp(join(tmpdir(), 'ordinary-adapter-checkout-')), repository = join(root, 'repo');
  t.after(() => rm(root, {recursive: true, force: true})); await mkdir(repository);
  const git = (args: string[]) => execFileSync('git', args, {cwd: repository, encoding: 'utf8'}).trim();
  git(['init', '--quiet']); await writeFile(join(repository, 'original'), 'fixed\n'); git(['add', 'original']);
  git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'fixture']);
  for (const [name, directory, adapter, manifestFile] of [
    ['ordinary-operations', 'ordinary-operation', 'node', 'packed-client-packages.json'],
    ['ordinary-native', 'ordinary-native', 'native', 'release.json'],
    ['ordinary-python', 'ordinary-python', 'python', 'cohort.json'],
    ['ordinary-node-priority', 'ordinary-node-priority', 'node', 'packed-client-packages.json'],
    ['ordinary-python-priority', 'ordinary-python-priority', 'python', 'cohort.json'],
  ]) {
    const job = workflow.jobs[name], bind = job.steps.find(step => step.id === 'package-source');
    const download = job.steps.findIndex(step => step.uses?.startsWith('actions/download-artifact@'));
    const index = job.steps.indexOf(bind!); assert(download < index);
    const prepare = job.steps.findIndex(step => step.run?.includes('npm run build:typescript'));
    assert(prepare >= 0 && prepare < download, 'Prepare the matching controller before artifact discovery');
    assert.equal(bind!.env!.PACKAGE_ADAPTER, adapter);
    assert.equal(bind!.env!.PACKAGE_EVENT_HEAD_SHA, '${{ github.event.pull_request.head.sha || github.sha }}');
    assert.match(bind!.run!, /git fetch --no-tags --depth=1 origin "\$source_sha"/u);
    assert.match(bind!.run!, /bash scripts\/ci-checkout-artifact-source\.sh "\$source_sha"/u); assert(!bind!.run!.includes('--force'));
    assert.match(bind!.run!, /PACKAGE_BUILD_SOURCE_SHA=\$source_sha/u);
    for (const step of job.steps.slice(index + 1)) assert(!/\$GITHUB_SHA|environ\['GITHUB_SHA'\]/u.test(step.run ?? ''));
    const base = join(root, directory); await mkdir(join(base, 'packages'), {recursive: true});
    const bytes = Buffer.from('explicit original manifest\n'), path = join(base, 'packages', manifestFile);
    await writeFile(path, bytes);
    const binding = {sourceSha: git(['rev-parse', 'HEAD']), manifestFile, manifestSha256: hash(bytes)};
    await writeFile(join(base, 'source.json'), JSON.stringify(binding));
    const body = bind!.run!.match(/<<'JS'\n([\s\S]*?)\nJS\n/u)![1]
      .replace("'./scripts/packed-client-packages.mjs'", JSON.stringify(new URL('./packed-client-packages.mjs', import.meta.url).href));
    const run = () => spawnSync(process.execPath, ['--input-type=module', '-e', body], {
      cwd: repository, env: {...process.env, RUNNER_TEMP: root}, encoding: 'utf8', timeout: 5000});
    assert.equal(run().status, 0, name);
    await writeFile(path, Buffer.concat([bytes, Buffer.from(' ')])); assert.notEqual(run().status, 0, 'Changed original bytes');
    await writeFile(path, bytes); await writeFile(join(repository, 'original'), 'dirty'); assert.notEqual(run().status, 0);
    git(['checkout', '--', 'original']);
    await writeFile(join(base, 'source.json'), JSON.stringify({...binding, sourceSha: 'f'.repeat(40)}));
    assert.notEqual(run().status, 0, 'Foreign checkout');
  }
});

test('Native approval keeps event head and exact same-head or PR-merge build identities separate', () => {
  for (const merge of [false, true]) {
    const p = nativeApprovalProvenance({merge}), before = structuredClone(p);
    const result = validateNativeApprovalSource(p) as NativeEvidence;
    assert.equal(result.eventHeadSha, sha); assert.equal(result.sourceSha, p.manifest.sourceSha);
    assert.equal(result.relation, merge ? 'pull-request-merge' : 'same-head');
    assert.equal(result.sourceTreeSha, p.headCommit.tree.sha);
    assert.deepEqual(result.sourceParents, p.sourceCommit.parents.map(value => value.sha));
    assert.equal(result.sourceRunStatus, 'in_progress'); assert.equal(result.sourceRunConclusion, null);
    assert.match(result.qualification, /final source-run CI acceptance remains separate/u);
    assert.equal(result.artifactDigest, p.artifact.digest); assert.equal(result.manifestSha256, p.manifestSha256);
    assert.deepEqual(p, before, 'Neither an event identity nor a manifest is relabeled');
    assert.throws(() => validatePerformanceProcessPackageProducer({...p, nativeApproval: false}));
  }
});

test('Native approval records recognized aggregate scheduling states without weakening its successful producer', () => {
  for (const status of ['queued', 'requested', 'waiting', 'pending', 'in_progress', 'completed']) {
    for (const merge of [false, true]) {
      const p = nativeApprovalProvenance({merge});
      Object.assign(p.run, {status, conclusion: status === 'completed' ? 'failure' : null});
      const before = structuredClone(p), result = validateNativeApprovalSource(p) as NativeEvidence;
      assert.equal(result.sourceRunStatus, status);
      assert.equal(result.sourceRunConclusion, p.run.conclusion);
      assert.equal(result.producerJobConclusion, 'success');
      assert.equal(result.artifactDigest, p.artifact.digest);
      assert.equal(result.relation, merge ? 'pull-request-merge' : 'same-head');
      assert.match(result.qualification, /final source-run CI acceptance remains separate/u);
      assert.deepEqual(p, before);
      if (status !== 'completed') {
        assert.throws(() => validatePerformanceProcessPackageProducer({...p, nativeApproval: false}));
      }
    }
    for (const mutate of [(p: NativeFixtureProducer) => {p.jobs[0].status = 'queued';},
      (p: NativeFixtureProducer) => {p.jobs[0].status = 'in_progress';}, (p: NativeFixtureProducer) => {p.jobs[0].conclusion = 'failure';},
      (p: NativeFixtureProducer) => {p.jobs[0].conclusion = 'cancelled';}, (p: NativeFixtureProducer) => {p.jobs[0].conclusion = 'skipped';},
      (p: NativeFixtureProducer) => {(p.jobs[0] as {conclusion: string | null}).conclusion = null;}]) {
      const p = nativeApprovalProvenance(); p.run.status = status; mutate(p);
      assert.throws(() => validateNativeApprovalSource(p));
    }
  }
  for (const status of [undefined, null, '', 'unknown', 'success', 'failure', 'cancelled', 'skipped', 1]) {
    const p = nativeApprovalProvenance(); (p.run as {status: unknown}).status = status;
    assert.throws(() => validateNativeApprovalSource(p), /Unrecognized source workflow scheduling state/u);
  }
});

function nativeCpuProvenance() {
  const p = nativeApprovalProvenance({merge: true});
  Object.assign(p.run, {status: 'completed', conclusion: 'failure'});
  Object.assign(p.jobs[0], {conclusion: 'failure', steps: [
    'Produce normal selected Linux Local artifact',
    'Require Local payload in the selected npm cohort',
    'Require actual bounded Crypto allocator conformance',
  ].map(name => ({name, status: 'completed', conclusion: 'success'}))});
  return p;
}

function advanceDiagnosticHead(p: NativeFixtureProducer) {
  const current = 'f'.repeat(40), pr = p.run.pull_requests![0];
  Object.assign(p.run, {head_commit: {id: sha}, head_branch: 'reviewed-branch'});
  Object.assign(pr, {url: `https://api.github.com/repos/${p.repository}/pulls/${pr.number}`});
  Object.assign(pr.head, {sha: current, ref: p.run.head_branch}); pr.base.ref = 'main';
  p.diagnosticHeadComparison = {html_url: `https://github.com/${p.repository}/compare/${sha}...${current}`,
    status: 'ahead', behind_by: 0, ahead_by: 1, total_commits: 1,
    base_commit: {sha}, merge_base_commit: {sha}, commits: [{sha: current}]} as ComparisonProof as ComparisonInput;
  return p;
}

test('historical diagnostic binds an advanced PR head to the immutable producer without granting acceptance', () => {
  const p = advanceDiagnosticHead(nativeCpuProvenance()), before = structuredClone(p);
  const actual = validateNativeApprovalDiagnosticSource(p) as NativeEvidence;
  assert.equal(actual.eventHeadSha, sha); assert.equal(actual.sourceSha, p.manifest.sourceSha);
  assert.equal(actual.diagnosticOnly, true); assert.equal(actual.acceptanceEligible, false);
  assert.deepEqual(p, before);
  p.jobs[0].conclusion = 'success';
  assert.throws(() => validateNativeApprovalSource(p), 'Formal validation still requires its current PR head');
  for (const mutate of [(p: ReturnType<typeof advanceDiagnosticHead>) => delete p.diagnosticHeadComparison,
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.head_sha = '0'.repeat(40), (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.head_commit.id = '0'.repeat(40),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.pull_requests[0].head.repo.id++, (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.pull_requests[0].base.repo.id++,
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.pull_requests[0].number++, (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.pull_requests[0].head.ref = 'foreign',
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.pull_requests[0].url = 'https://api.github.com/repos/foreign/repo/pulls/5',
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.run.repository.full_name = 'foreign/repo', (p: ReturnType<typeof advanceDiagnosticHead>) => p.sourceCommit.parents.reverse(),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.sourceCommit.tree.sha = '0'.repeat(40), (p: ReturnType<typeof advanceDiagnosticHead>) => p.manifest.sourceSha = '0'.repeat(40),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.artifact.workflow_run.head_sha = '0'.repeat(40), (p: ReturnType<typeof advanceDiagnosticHead>) => p.artifact.digest = '',
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.status = 'diverged', (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.behind_by = 1,
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.base_commit.sha = '0'.repeat(40),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.merge_base_commit.sha = '0'.repeat(40),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.html_url = 'https://github.com/foreign/repo/compare/old...new',
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.commits[0].sha = '0'.repeat(40),
    (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.total_commits = 101, (p: ReturnType<typeof advanceDiagnosticHead>) => p.diagnosticHeadComparison!.commits = [],
  ]) {
    const changed = advanceDiagnosticHead(nativeCpuProvenance()); mutate(changed);
    assert.throws(() => validateNativeApprovalDiagnosticSource(changed));
  }
});

test('CPU-only producer diagnosis retains failed outcomes and cannot enter formal acceptance', () => {
  const p = nativeCpuProvenance(), before = structuredClone(p);
  const result = validateNativeApprovalDiagnosticSource(p) as NativeEvidence;
  assert.equal(result.purpose, 'native-approval-cpu-diagnostic');
  assert.equal(result.acceptanceEligible, false); assert.equal(result.diagnosticOnly, true);
  assert.equal(result.producerJobConclusion, 'failure'); assert.equal(result.sourceRunConclusion, 'failure');
  assert.equal(result.sourceSha, p.manifest.sourceSha); assert.equal(result.sourceTreeSha, p.headCommit.tree.sha);
  assert.equal(result.artifactDigest, p.artifact.digest); assert.deepEqual(p, before);
  for (const flags of [{}, {purpose: result.purpose}, {diagnosticOnly: true}, {allowFailedProducer: true},
    {nativeApproval: true, acceptanceEligible: true}]) {
    assert.throws(() => validateNativeApprovalSource({...p, ...flags}));
    assert.throws(() => validatePerformanceBuildSource({...p, ...flags}));
    assert.throws(() => validatePerformanceProcessPackageProducer({...p, ...flags}));
  }
  assert.throws(() => assertNativeApprovalAcceptanceBinding(result));
  const accepted = validateNativeApprovalSource(nativeApprovalProvenance()) as NativeEvidence;
  assert.doesNotThrow(() => assertNativeApprovalAcceptanceBinding(accepted));
  assert.throws(() => assertNativeApprovalAcceptanceBinding({...accepted, ...result, acceptanceEligible: true}));
});

test('CPU diagnosis requires all exact successful build steps and original provenance', () => {
  for (const mutate of [(p: NativeFixtureProducer) => p.jobs[0].steps!.pop(), (p: NativeFixtureProducer) => p.jobs[0].steps!.push({...p.jobs[0].steps![0]}),
    (p: NativeFixtureProducer) => p.jobs[0].steps![1].conclusion = 'failure', (p: NativeFixtureProducer) => p.jobs[0].steps![2].status = 'in_progress',
    (p: NativeFixtureProducer) => p.jobs[0].conclusion = 'cancelled', (p: NativeFixtureProducer) => p.jobs[0].run_attempt++,
    (p: NativeFixtureProducer) => p.jobs[0].head_sha = 'f'.repeat(40), (p: NativeFixtureProducer) => p.artifact.digest = '',
    (p: NativeFixtureProducer) => p.artifact.workflow_run.repository_id++, (p: NativeFixtureProducer) => p.run.head_sha = 'f'.repeat(40),
    (p: NativeFixtureProducer) => p.artifact.name = 'native-cli-linux-local-17-1', (p: NativeFixtureProducer) => p.adapter = 'python',
    (p: NativeFixtureProducer) => p.producerJob = 'client-packages', (p: NativeFixtureProducer) => p.sourceCommit.tree.sha = 'f'.repeat(40),
    (p: NativeFixtureProducer) => p.sourceCommit.parents.reverse(), (p: NativeFixtureProducer) => p.manifest.sourceSha = 'f'.repeat(40)]) {
    const p = nativeCpuProvenance(); mutate(p);
    assert.throws(() => validateNativeApprovalDiagnosticSource(p));
  }
});

test('CPU artifact extraction verifies the whole ZIP and takes only original release members', async t => {
  const root = await mkdtemp(join(tmpdir(), 'native-cpu-original-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const p = nativeCpuProvenance(), payload = Buffer.from('not executable: immutable archive test bytes');
  for (const item of p.manifest.packages as {name: string;file: string}[]) Object.assign(item, {version: p.manifest.cohort.packageVersion,
    file: `${item.name.replace('@', '').replace('/', '-')}-${p.manifest.cohort.packageVersion}.tgz`,
    bytes: payload.length, sha256: hash(payload)});
  const bytes = Buffer.from(JSON.stringify(p.manifest)); p.manifestSha256 = hash(bytes);
  const archive = join(root, 'original.zip');
  const zipped = storedZip({'release/release.json': bytes,
    ...Object.fromEntries((p.manifest.packages as {name: string;file: string}[]).map(item => [`release/${item.file}`, payload])),
    'private-business-receipt.json': 'must not be extracted'});
  p.artifact.digest = `sha256:${hash(zipped)}`; await writeFile(archive, zipped);
  const producer = validateNativeApprovalDiagnosticProducer(p), output = join(root, 'release');
  const extraction = await extractNativeApprovalDiagnosticArtifact({archive, producer, output});
  assert.equal(extraction.archiveSha256, hash(zipped)); assert.equal(extraction.acceptanceEligible, false);
  assert.deepEqual(await readFile(join(output, 'release.json')), bytes);
  for (const item of p.manifest.packages as {name: string;file: string}[]) assert.deepEqual(await readFile(join(output, item.file)), payload);
  await assert.rejects(readFile(join(output, 'private-business-receipt.json')), {code: 'ENOENT'});
  await assert.rejects(extractNativeApprovalDiagnosticArtifact({archive, output: join(root, 'foreign'),
    producer: {...producer, artifactDigest: 'sha256:' + '0'.repeat(64)}}), /SHA-256 mismatch/u);
  await assert.rejects(extractNativeApprovalDiagnosticArtifact({archive, output: join(root, 'formal'),
    producer: validateNativeApprovalSource(nativeApprovalProvenance())}));
  const fetchMetadata: MetadataFetcher = async url => ({ok: true, text: async () => JSON.stringify(
    url.endsWith('/runs/17') ? p.run : url.endsWith('/artifacts/23') ? p.artifact
    : url.includes('/jobs?') ? {total_count: 1, jobs: p.jobs}
    : url.endsWith('/' + sha) ? p.headCommit : p.sourceCommit)} as Awaited<ReturnType<MetadataFetcher>>);
  const actual = await inspectNativeApprovalDiagnosticProducer({...p, token: 'test-only',
    nativePackages: output, diagnosticArchive: archive}, fetchMetadata) as InspectionEvidence;
  assert.equal(actual.archiveSha256, hash(zipped)); assert.equal(actual.manifestSha256, hash(bytes));
  assert.equal(actual.acceptanceEligible, false); assert.equal(actual.producerJobConclusion, 'failure');
  await assert.rejects(inspectPerformancePackageProducer({...p, token: 'test-only',
    purpose: actual.purpose, nativePackages: output, diagnosticArchive: archive} as InspectionInput, fetchMetadata));
  // Exercise the same real CLI commands and arities used by the workflow.
  // Only the network transport is substituted; parsing, purpose selection,
  // artifact extraction and source validation execute their production code.
  const metadataPath = join(root, 'metadata.json'), preload = join(root, 'fetch-only.mjs');
  const metadata = () => Object.fromEntries([
    [`https://api.github.com/repos/${p.repository}/actions/runs/17`, p.run],
    [`https://api.github.com/repos/${p.repository}/actions/artifacts/23`, p.artifact],
    [`https://api.github.com/repos/${p.repository}/actions/runs/17/attempts/2/jobs?per_page=100&page=1`,
      {total_count: 1, jobs: p.jobs}],
    [`https://api.github.com/repos/${p.repository}/git/commits/${p.sourceSha}`, p.headCommit],
    [`https://api.github.com/repos/${p.repository}/git/commits/${p.manifest.sourceSha}`, p.sourceCommit],
  ]);
  await writeFile(metadataPath, JSON.stringify(metadata()));
  await writeFile(preload, `import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const metadata = JSON.parse(readFileSync(process.env.ACTQL_NATIVE_CPU_METADATA, 'utf8'));
globalThis.fetch = async (url, options) => {
  assert.equal(options.redirect, 'error');
  assert.equal(options.headers.Authorization, 'Bearer test-only');
  assert(Object.hasOwn(metadata, url), 'Unexpected metadata request');
  return {ok: true, text: async () => JSON.stringify(metadata[url])};
};
`);
  const cli = (args: string[]) => spawnSync(process.execPath, ['--import', preload,
    fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url)), ...args],
  {encoding: 'utf8', timeout: 5000, env: {...process.env, ACTQL_NATIVE_CPU_METADATA: metadataPath,
    GITHUB_EVENT_NAME: 'workflow_dispatch', GITHUB_REPOSITORY: p.repository, GITHUB_TOKEN: 'test-only', PACKAGE_EVENT_HEAD_SHA: p.sourceSha,
    PACKAGE_RUN_ID: p.runId, PACKAGE_ARTIFACT_ID: p.artifactId, PACKAGE_PRODUCER_JOB: p.producerJob}});
  const passed = (args: string[]) => {
    const result = cli(args); assert.equal(result.status, 0, result.stderr);
    return JSON.parse(result.stdout);
  };
  const cliProducer = passed(['inspect-native-approval-cpu-producer']);
  assert.equal(cliProducer.acceptanceEligible, false); assert.equal(cliProducer.producerJobConclusion, 'failure');
  const producerPath = join(root, 'producer.json'), cliOutput = join(root, 'cli-release');
  await writeFile(producerPath, JSON.stringify(cliProducer));
  assert.equal(passed(['extract-native-approval-cpu-artifact', archive, producerPath, cliOutput]).archiveSha256, hash(zipped));
  const cliSource = passed(['inspect-native-approval-cpu-source', cliOutput, archive]);
  assert.equal(cliSource.purpose, 'native-approval-cpu-diagnostic'); assert.equal(cliSource.acceptanceEligible, false);
  assert.equal(cliSource.archiveSha256, hash(zipped)); assert.equal(cliSource.sourceSha, p.manifest.sourceSha);
  for (const args of [['inspect-native-approval-cpu-producer', cliOutput],
    ['inspect-native-approval-cpu-source', cliOutput], ['inspect-native-approval-cpu-source', cliOutput, archive, archive],
    ['inspect-native-approval-producer'], ['inspect-native-approval-source', cliOutput]]) {
    const result = cli(args); assert.notEqual(result.status, 0); assert.equal(result.stdout, '');
  }
  p.jobs[0].conclusion = 'success'; await writeFile(metadataPath, JSON.stringify(metadata()));
  assert.equal(passed(['inspect-native-approval-producer']).acceptanceEligible, true);
  const formalSource = passed(['inspect-native-approval-source', cliOutput]);
  assert.equal(formalSource.purpose, 'native-approval-acceptance'); assert.equal(formalSource.acceptanceEligible, true);
  assert.equal(formalSource.sourceSha, cliSource.sourceSha); assert.equal(formalSource.archiveSha256, undefined);
  advanceDiagnosticHead(p);
  const freshCalls: string[] = [];
  const freshMetadata: MetadataFetcher = async url => {
    freshCalls.push(url);
    return {ok: true, text: async () => JSON.stringify(url.includes('/compare/') ? p.diagnosticHeadComparison
      : url.endsWith('/runs/17') ? p.run : url.endsWith('/artifacts/23') ? p.artifact
      : url.includes('/jobs?') ? {total_count: 1, jobs: p.jobs}
      : url.endsWith('/' + sha) ? p.headCommit : p.sourceCommit)} as Awaited<ReturnType<MetadataFetcher>>;
  };
  const historical = await inspectNativeApprovalDiagnosticProducer({...p, token: 'test-only',
    nativePackages: output, diagnosticArchive: archive}, freshMetadata) as InspectionEvidence;
  assert.equal(historical.eventHeadSha, sha); assert.equal(historical.archiveSha256, hash(zipped));
  assert.equal(historical.acceptanceEligible, false);
  assert(freshCalls.includes(`https://api.github.com/repos/${p.repository}/compare/${sha}...${p.run.pull_requests[0].head.sha}?per_page=100&page=1`));
  p.diagnosticHeadComparison!.status = 'diverged';
  await assert.rejects(inspectNativeApprovalDiagnosticProducer({...p, token: 'test-only',
    nativePackages: output, diagnosticArchive: archive}, freshMetadata), /ahead/u);
  await writeFile(join(output, 'release.json'), Buffer.concat([bytes, Buffer.from(' ')]));
  await assert.rejects(inspectNativeApprovalDiagnosticProducer({...p, token: 'test-only',
    nativePackages: output, diagnosticArchive: archive}, fetchMetadata));
});

test('Native approval rejects foreign runs attempts artifacts and uncompleted producers before collection', () => {
  assert.throws(() => validateNativeApprovalSource(ordinaryBuildProvenance('node')),
    'The Native-only entry must never admit a valid general Node producer');
  for (const mutate of [(p: NativeFixtureProducer) => {p.runId = '18';}, (p: NativeFixtureProducer) => {p.artifactId = '24';},
    (p: NativeFixtureProducer) => {p.run.repository.full_name = 'foreign/repo';}, (p: NativeFixtureProducer) => {p.run.head_sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.run.path = '.github/workflows/other.yml';}, (p: NativeFixtureProducer) => {p.run.status = 'unrecognized-state';},
    (p: NativeFixtureProducer) => {p.run.run_attempt++;}, (p: NativeFixtureProducer) => {p.artifact.workflow_run.id++;},
    (p: NativeFixtureProducer) => {p.artifact.workflow_run.head_sha = 'f'.repeat(40);}, (p: NativeFixtureProducer) => {p.artifact.expired = true;},
    (p: NativeFixtureProducer) => {p.artifact.workflow_run.repository_id++;}, (p: NativeFixtureProducer) => {p.artifact.workflow_run.head_repository_id++;},
    (p: NativeFixtureProducer) => {delete (p.run.repository as Partial<typeof p.run.repository>).id;}, (p: NativeFixtureProducer) => {p.jobs[0].id = 0;},
    (p: NativeFixtureProducer) => {p.artifact.digest = '';}, (p: NativeFixtureProducer) => {p.artifact.name = 'native-cli-linux-local-17-1';},
    (p: NativeFixtureProducer) => {p.jobs[0].run_id++;}, (p: NativeFixtureProducer) => {p.jobs[0].run_attempt++;},
    (p: NativeFixtureProducer) => {p.jobs[0].status = 'in_progress';}, (p: NativeFixtureProducer) => {p.jobs[0].conclusion = 'failure';},
    (p: NativeFixtureProducer) => {p.jobs = [];}, (p: NativeFixtureProducer) => {p.jobs.push({...p.jobs[0]});},
    (p: NativeFixtureProducer) => {p.producerJob = 'client-packages';}, (p: NativeFixtureProducer) => {p.adapter = 'python';},
  ]) {const p = nativeApprovalProvenance({merge: true}); mutate(p); assert.throws(() => validateNativeApprovalSource(p));}
});

function originalNativeWorkflow(p: NativeFixtureProducer): EventFixture {
  const pr = structuredClone(p.run.pull_requests[0]);
  pr.number = 5;
  return {runId: String(p.run.id), runAttempt: String(p.run.run_attempt), sourceSha: p.manifest.sourceSha,
    ref: 'refs/pull/5/merge', event: {number: 5, repository: structuredClone(p.run.repository), pull_request: pr}};
}

function advancedNativeBaseProvenance() {
  const p = nativeApprovalProvenance({merge: true});
  p.originalWorkflow = originalNativeWorkflow(p);
  const eventBase = p.originalWorkflow.event.pull_request.base.sha, actualBase = 'e'.repeat(40);
  p.sourceCommit.parents = [{sha: actualBase}, {sha}];
  // A mutable REST base is deliberately unrelated; it cannot supply this proof.
  p.run.pull_requests[0].base.sha = 'f'.repeat(40);
  const comparison = (base: string, head: string) => ({
    html_url: `https://github.com/${p.repository}/compare/${base}...${head}`,
    status: 'ahead', behind_by: 0, ahead_by: 1, total_commits: 1,
    base_commit: {sha: base}, merge_base_commit: {sha: base}, commits: [{sha: head}],
  });
  p.baseAdvanceComparisons = {eventBaseToActualBase: comparison(eventBase, actualBase),
    actualBaseToHead: comparison(actualBase, sha)} as NonNullable<FixtureBuild['baseAdvanceComparisons']>;
  return p;
}

test('Native approval admits only proved original-event base advance', () => {
  const p = advancedNativeBaseProvenance(), before = structuredClone(p);
  const actual = validateNativeApprovalSource(p) as NativeEvidence;
  assert.equal(actual.sourceSha, p.manifest.sourceSha);
  assert.deepEqual(actual.sourceParents, ['e'.repeat(40), sha]);
  assert.deepEqual(actual.workflowEvent, {runId: '17', runAttempt: '2',
    sourceSha: 'c'.repeat(40), ref: 'refs/pull/5/merge', repository: p.repository,
    repositoryId: 11, prNumber: 5, eventBaseSha: 'b'.repeat(40), eventHeadSha: sha});
  assert.deepEqual(actual.baseAdvance, {eventBaseSha: 'b'.repeat(40), actualBaseSha: 'e'.repeat(40),
    eventHeadSha: sha});
  assert.deepEqual(p, before, 'The original event/producer/commit records must not be rewritten');
});

test('Native approval refuses missing or foreign base advance evidence', () => {
  const mutations = [
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {delete p.originalWorkflow;}, (p: ReturnType<typeof advancedNativeBaseProvenance>) => {delete p.baseAdvanceComparisons;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {delete (p.baseAdvanceComparisons! as Partial<NonNullable<FixtureBuild['baseAdvanceComparisons']>>).eventBaseToActualBase;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {delete p.baseAdvanceComparisons!.actualBaseToHead;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {(p as {baseAdvanceComparisons?: unknown}).baseAdvanceComparisons = true;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.sourceCommit.parents.reverse();}, (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.sourceCommit.parents.pop();},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.sourceCommit.parents.push({sha: 'f'.repeat(40)});},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.sourceCommit.parents[1].sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.sourceCommit.tree.sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.eventBaseToActualBase.html_url = 'https://github.com/foreign/repo/compare/base...head';},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.eventBaseToActualBase.base_commit.sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.eventBaseToActualBase.merge_base_commit.sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.eventBaseToActualBase.status = 'behind';},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.status = 'diverged';},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.behind_by = 1;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.commits = [];},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.commits[0].sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.total_commits = 101;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {(p.baseAdvanceComparisons!.actualBaseToHead! as {total_commits: unknown}).total_commits = true;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.baseAdvanceComparisons!.actualBaseToHead!.ahead_by = 2;},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.originalWorkflow!.event.pull_request.head.sha = 'f'.repeat(40);},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.originalWorkflow!.runAttempt = '3';},
    (p: ReturnType<typeof advancedNativeBaseProvenance>) => {p.adapter = 'python'; p.nativeApproval = false; p.producerJob = 'normal-python';
      p.jobs[0].name = p.producerJob; p.artifact.name = 'python-packages-17-2';},
  ];
  for (const [index, mutate] of mutations.entries()) {
    const p = advancedNativeBaseProvenance(); mutate(p);
    assert.throws(() => validateNativeApprovalSource(p), `Unproved or foreign advance ${index}`);
  }
  const p = advancedNativeBaseProvenance();
  // Equal content and both base parents in the head are not ancestry of the
  // actual merge commit. The official merge-base observation must still agree.
  p.baseAdvanceComparisons!.actualBaseToHead!.merge_base_commit.sha = 'b'.repeat(40);
  assert.throws(() => validateNativeApprovalSource(p));
});

test('Native approval reader fetches exact constrained base advance proof', async t => {
  const root = await mkdtemp(join(tmpdir(), 'native-base-advance-reader-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const p = advancedNativeBaseProvenance(), calls: string[] = [];
  await writeFile(join(root, 'release.json'), JSON.stringify(p.manifest));
  const prefix = `https://api.github.com/repos/${p.repository}/`;
  const first = `${prefix}compare/${'b'.repeat(40)}...${'e'.repeat(40)}?per_page=100&page=1`;
  const second = `${prefix}compare/${'e'.repeat(40)}...${sha}?per_page=100&page=1`;
  const records = {
    [`${prefix}actions/runs/17`]: p.run, [`${prefix}actions/artifacts/23`]: p.artifact,
    [`${prefix}actions/runs/17/attempts/2/jobs?per_page=100&page=1`]: {total_count: 1, jobs: p.jobs},
    [`${prefix}git/commits/${sha}`]: p.headCommit,
    [`${prefix}git/commits/${p.manifest.sourceSha}`]: p.sourceCommit,
    [first]: p.baseAdvanceComparisons!.eventBaseToActualBase,
    [second]: p.baseAdvanceComparisons!.actualBaseToHead,
  };
  const fetchMetadata: MetadataFetcher = async (url, options) => {
    calls.push(url); assert.equal(options.redirect, 'error');
    assert.equal((options.headers as Record<string, string>).Authorization, 'Bearer test-only');
    assert(Object.hasOwn(records, url), `Unexpected metadata endpoint: ${url}`);
    return {ok: true, text: async () => JSON.stringify(records[url])} as Awaited<ReturnType<MetadataFetcher>>;
  };
  const options = {...p, baseAdvanceComparisons: true, token: 'test-only', nativePackages: root};
  const result = await inspectPerformancePackageProducer(options, fetchMetadata) as InspectionEvidence;
  assert.deepEqual(result.baseAdvance, {eventBaseSha: 'b'.repeat(40), actualBaseSha: 'e'.repeat(40), eventHeadSha: sha});
  assert.deepEqual(calls.filter(url => url.includes('/compare/')), [first, second]);
  assert.equal(result.workflowEvent!.eventBaseSha, 'b'.repeat(40));
  assert.deepEqual(result.sourceParents, ['e'.repeat(40), sha]);
  const correct = records[second];
  for (const comparison of [undefined, {...correct, status: 'diverged'},
    {...correct, commits: []}, {...correct, merge_base_commit: {sha: 'f'.repeat(40)}}]) {
    (records as Record<string, unknown>)[second] = comparison;
    await assert.rejects(inspectPerformancePackageProducer(options, fetchMetadata));
  }
  records[second] = correct; calls.length = 0;
  const foreign = structuredClone(p.originalWorkflow); foreign!.runAttempt = '3';
  await assert.rejects(inspectPerformancePackageProducer({...options, originalWorkflow: foreign}, fetchMetadata));
  assert(!calls.some(url => url.includes('/compare/')), 'A foreign event cannot initiate ancestry resolution');
});

test('Native approval CLI keeps original event distinct from actual advanced parents', async t => {
  const root = await mkdtemp(join(tmpdir(), 'native-base-advance-cli-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const p = advancedNativeBaseProvenance();
  const eventPath = join(root, 'event.json'), recordsPath = join(root, 'records.json');
  const preload = join(root, 'fetch-original-metadata.mjs');
  await writeFile(join(root, 'release.json'), JSON.stringify(p.manifest));
  await writeFile(eventPath, JSON.stringify(p.originalWorkflow!.event));
  const prefix = `https://api.github.com/repos/${p.repository}/`;
  const records = {
    [`${prefix}actions/runs/17`]: p.run, [`${prefix}actions/artifacts/23`]: p.artifact,
    [`${prefix}actions/runs/17/attempts/2/jobs?per_page=100&page=1`]: {total_count: 1, jobs: p.jobs},
    [`${prefix}git/commits/${sha}`]: p.headCommit,
    [`${prefix}git/commits/${p.manifest.sourceSha}`]: p.sourceCommit,
    [`${prefix}compare/${'b'.repeat(40)}...${'e'.repeat(40)}?per_page=100&page=1`]: p.baseAdvanceComparisons!.eventBaseToActualBase,
    [`${prefix}compare/${'e'.repeat(40)}...${sha}?per_page=100&page=1`]: p.baseAdvanceComparisons!.actualBaseToHead,
  };
  await writeFile(recordsPath, JSON.stringify(records));
  await writeFile(preload, `import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const records = JSON.parse(readFileSync(process.env.METADATA_FIXTURE, 'utf8'));
globalThis.fetch = async (url, options) => {
  assert.equal(options.redirect, 'error'); assert.equal(options.headers.Authorization, 'Bearer test-only');
  assert(Object.hasOwn(records, url), 'Unexpected metadata endpoint');
  return {ok: true, text: async () => JSON.stringify(records[url])};
};
`);
  const invoke = (overrides = {}) => spawnSync(process.execPath, ['--import', preload,
    fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url)),
    'inspect-native-approval-source', root], {encoding: 'utf8', timeout: 5000,
    env: {...process.env, METADATA_FIXTURE: recordsPath, GITHUB_REPOSITORY: p.repository,
      GITHUB_TOKEN: 'test-only', GITHUB_RUN_ID: '17', GITHUB_RUN_ATTEMPT: '2',
      GITHUB_SHA: p.manifest.sourceSha, GITHUB_REF: 'refs/pull/5/merge',
      GITHUB_EVENT_NAME: 'pull_request', GITHUB_EVENT_PATH: eventPath,
      PACKAGE_EVENT_HEAD_SHA: sha, PACKAGE_RUN_ID: '17', PACKAGE_ARTIFACT_ID: '23',
      PACKAGE_PRODUCER_JOB: p.producerJob, ...overrides}});
  const actual = invoke(); assert.equal(actual.status, 0, actual.stderr);
  const value = JSON.parse(actual.stdout);
  assert.deepEqual(value.sourceParents, ['e'.repeat(40), sha]);
  assert.equal(value.workflowEvent.eventBaseSha, 'b'.repeat(40));
  assert.equal(value.workflowEvent.sourceSha, p.manifest.sourceSha);
  for (const override of [{GITHUB_RUN_ATTEMPT: '3'}, {GITHUB_SHA: sha},
    {GITHUB_REF: 'refs/pull/6/merge'}, {GITHUB_EVENT_NAME: 'workflow_dispatch'}]) {
    const refused = invoke(override); assert.notEqual(refused.status, 0); assert.equal(refused.stdout, '');
  }
  const endpoint = `${prefix}compare/${'e'.repeat(40)}...${sha}?per_page=100&page=1`;
  (records[endpoint] as ComparisonInput).merge_base_commit.sha = 'b'.repeat(40);
  await writeFile(recordsPath, JSON.stringify(records));
  const refused = invoke(); assert.notEqual(refused.status, 0); assert.equal(refused.stdout, '');
});

test('Native approval keeps original event parents when the REST PR base changes', () => {
  const p = nativeApprovalProvenance({merge: true});
  p.originalWorkflow = originalNativeWorkflow(p);
  p.run.pull_requests[0].base.sha = 'f'.repeat(40);
  const actual = validateNativeApprovalSource(p) as NativeEvidence;
  assert.equal(actual.sourceSha, 'c'.repeat(40));
  assert.deepEqual(actual.sourceParents, ['b'.repeat(40), sha]);
  const withoutOriginal = structuredClone(p); delete withoutOriginal.originalWorkflow;
  assert.throws(() => validateNativeApprovalSource(withoutOriginal), /original PR base\/head parents/u);
});

test('Native approval refuses foreign original events and workflow contexts', () => {
  for (const mutate of [
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.runId = '18';}, (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.runAttempt = '3';},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.sourceSha = 'f'.repeat(40);},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.ref = 'refs/pull/6/merge';},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.number++;}, (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.number++;},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.repository.id++;},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.repository.full_name = 'foreign/repo';},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.head.repo.id++;},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.base.repo.id++;},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.head.sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.base.sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.originalWorkflow.event.pull_request.base.sha = '';},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {delete (p.originalWorkflow.event as Partial<EventFixture['event']>).pull_request;},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.sourceCommit.parents.reverse();}, (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.sourceCommit.parents.pop();},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.sourceCommit.tree.sha = 'f'.repeat(40);}, (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.jobs[0].conclusion = 'failure';},
    (p: NativeFixtureProducer & {originalWorkflow: EventFixture}) => {p.artifact.digest = '';},
  ]) {
    const p = nativeApprovalProvenance({merge: true}); p.originalWorkflow = originalNativeWorkflow(p);
    mutate(p as NativeFixtureProducer & {originalWorkflow: EventFixture}); assert.throws(() => validateNativeApprovalSource(p));
  }
});

test('Native approval CLI reads the original same-run event before source binding', async t => {
  const root = await mkdtemp(join(tmpdir(), 'native-original-event-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const p = nativeApprovalProvenance({merge: true}), original = originalNativeWorkflow(p);
  p.run.pull_requests[0].base.sha = 'f'.repeat(40);
  const eventPath = join(root, 'event.json'), metadataPath = join(root, 'metadata.json');
  const preload = join(root, 'metadata-fetch.mjs');
  await writeFile(join(root, 'release.json'), JSON.stringify(p.manifest));
  await writeFile(eventPath, JSON.stringify(original.event));
  await writeFile(metadataPath, JSON.stringify({
    [`https://api.github.com/repos/${p.repository}/actions/runs/17`]: p.run,
    [`https://api.github.com/repos/${p.repository}/actions/artifacts/23`]: p.artifact,
    [`https://api.github.com/repos/${p.repository}/actions/runs/17/attempts/2/jobs?per_page=100&page=1`]:
      {total_count: 1, jobs: p.jobs},
    [`https://api.github.com/repos/${p.repository}/git/commits/${p.sourceSha}`]: p.headCommit,
    [`https://api.github.com/repos/${p.repository}/git/commits/${p.manifest.sourceSha}`]: p.sourceCommit,
  }));
  await writeFile(preload, `import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const records = JSON.parse(readFileSync(process.env.METADATA_FIXTURE, 'utf8'));
globalThis.fetch = async (url, options) => {
  assert.equal(options.redirect, 'error');
  assert.equal(options.headers.Authorization, 'Bearer test-only');
  assert(Object.hasOwn(records, url), 'Unexpected metadata request');
  return {ok: true, text: async () => JSON.stringify(records[url])};
};
`);
  const invoke = (overrides = {}) => spawnSync(process.execPath, ['--import', preload,
    fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url)),
    'inspect-native-approval-source', root], {encoding: 'utf8', timeout: 5000,
    env: {...process.env, METADATA_FIXTURE: metadataPath, GITHUB_REPOSITORY: p.repository,
      GITHUB_TOKEN: 'test-only', GITHUB_RUN_ID: '17', GITHUB_RUN_ATTEMPT: '2',
      GITHUB_SHA: p.manifest.sourceSha, GITHUB_REF: 'refs/pull/5/merge',
      GITHUB_EVENT_NAME: 'pull_request', GITHUB_EVENT_PATH: eventPath,
      PACKAGE_EVENT_HEAD_SHA: p.sourceSha, PACKAGE_RUN_ID: '17', PACKAGE_ARTIFACT_ID: '23',
      PACKAGE_PRODUCER_JOB: p.producerJob, ...overrides}});
  const actual = invoke(); assert.equal(actual.status, 0, actual.stderr);
  assert.deepEqual(JSON.parse(actual.stdout).sourceParents, ['b'.repeat(40), sha]);
  for (const overrides of [{GITHUB_RUN_ID: '18'}, {GITHUB_RUN_ATTEMPT: '3'},
    {GITHUB_SHA: 'f'.repeat(40)}, {GITHUB_REF: 'refs/pull/6/merge'}, {GITHUB_EVENT_PATH: join(root, 'missing-event.json')},
    {GITHUB_EVENT_NAME: 'workflow_dispatch'}]) {
    const refused = invoke(overrides); assert.notEqual(refused.status, 0); assert.equal(refused.stdout, '');
  }
  const changed = structuredClone(original.event); changed.pull_request.base.sha = 'e'.repeat(40);
  await writeFile(eventPath, JSON.stringify(changed));
  const refused = invoke(); assert.notEqual(refused.status, 0); assert.equal(refused.stdout, '');
});

test('Native approval rejects wrong merge parents tree manifest source or original PR correspondence', () => {
  for (const mutate of [(p: NativeFixtureProducer) => {p.run.event = 'push';}, (p: NativeFixtureProducer) => {p.run.pull_requests = [];},
    (p: NativeFixtureProducer) => {p.run.pull_requests[0].head.sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.run.pull_requests[0].head.repo.id++;}, (p: NativeFixtureProducer) => {p.run.pull_requests[0].base.repo.id++;},
    (p: NativeFixtureProducer) => {p.sourceCommit.parents.reverse();}, (p: NativeFixtureProducer) => {p.sourceCommit.parents.pop();},
    (p: NativeFixtureProducer) => {p.sourceCommit.parents[0].sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.sourceCommit.parents[1].sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.headCommit.sha = 'f'.repeat(40);}, (p: NativeFixtureProducer) => {p.sourceCommit.sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.sourceCommit.tree.sha = 'f'.repeat(40);}, (p: NativeFixtureProducer) => {p.manifest.sourceSha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.run.referenced_workflows = [];}, (p: NativeFixtureProducer) => {p.run.referenced_workflows[0].sha = 'f'.repeat(40);},
    (p: NativeFixtureProducer) => {p.run.referenced_workflows[0].ref = 'refs/pull/6/merge';},
  ]) {const p = nativeApprovalProvenance({merge: true}); mutate(p); assert.throws(() => validateNativeApprovalSource(p));}
});

test('Native approval inspection admits the original manifest before binding immutable Git metadata', async t => {
  const root = await mkdtemp(join(tmpdir(), 'native-approval-source-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const p = nativeApprovalProvenance({merge: true}), calls: string[] = [];
  await writeFile(join(root, 'release.json'), JSON.stringify(p.manifest));
  const fetchMetadata: MetadataFetcher = async url => {
    calls.push(url);
    const value = url.endsWith('/runs/17') ? p.run : url.endsWith('/artifacts/23') ? p.artifact
      : url.includes('/jobs?') ? {total_count: 1, jobs: p.jobs}
      : url.endsWith('/' + sha) ? p.headCommit : p.sourceCommit;
    return {ok: true, text: async () => JSON.stringify(value)} as Awaited<ReturnType<MetadataFetcher>>;
  };
  const result = await inspectPerformancePackageProducer({...p, nativePackages: root, token: 'test-only'}, fetchMetadata) as InspectionEvidence;
  assert.equal(result.sourceSha, p.sourceCommit.sha); assert.equal(result.manifestSha256, p.manifestSha256);
  assert(calls.some(url => url.includes('/attempts/2/jobs?')));
  assert.equal(calls.filter(url => url.includes('/git/commits/')).length, 2);
  await writeFile(join(root, 'release.json'), JSON.stringify({...p.manifest, unreviewed: true}));
  calls.length = 0;
  await assert.rejects(inspectPerformancePackageProducer({...p, nativePackages: root, token: 'test-only'}, fetchMetadata));
  assert(!calls.some(url => url.includes('/git/commits/')), 'Tampered manifest refuses before source resolution');
  await writeFile(join(root, 'release.json'), JSON.stringify(p.manifest));
  p.jobs = []; calls.length = 0;
  await assert.rejects(inspectPerformancePackageProducer({...p, nativePackages: root, token: 'test-only'}, fetchMetadata));
  assert(!calls.some(url => url.includes('/git/commits/')), 'Absent producer cannot select a build source');
});

test('Native-only workflow binds build source before collection and refuses changed manifests or dirty source', async t => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const job = workflow.jobs['native-approval'];
  const inspect = job.steps.find(step => step.run?.includes(' inspect-native-approval-producer'));
  const bind = job.steps.find(step => step.run?.includes(' inspect-native-approval-source'));
  const download = job.steps.find(step => step.uses?.startsWith('actions/download-artifact@'));
  const collect = job.steps.find(step => step.run?.includes('scripts/test-native-approval-performance.mjs'));
  const prepare = job.steps.findIndex(step => step.run?.includes('npm run build:typescript'));
  assert(prepare >= 0 && prepare < job.steps.indexOf(inspect!));
  assert(job.steps.indexOf(inspect!) < job.steps.indexOf(download!));
  assert(job.steps.indexOf(download!) < job.steps.indexOf(bind!));
  assert(job.steps.indexOf(bind!) < job.steps.indexOf(collect!));
  assert.equal(inspect!.env!.PACKAGE_EVENT_HEAD_SHA, bind!.env!.PACKAGE_EVENT_HEAD_SHA);
  assert.match(bind!.run!, /git fetch --no-tags --depth=1 origin "\$source_sha"/u);
  assert.match(bind!.run!, /bash scripts\/ci-checkout-artifact-source\.sh "\$source_sha"/u);
  assert(!bind!.run!.includes('--force')); assert(!collect!.run!.includes('--source'));
  for (const event of ['workflow_dispatch', 'workflow_call']) {
    assert.equal(workflow.on![event].inputs['native-approval-source-sha'].default, '');
  }
  const root = await mkdtemp(join(tmpdir(), 'native-approval-checkout-')), repository = join(root, 'repo');
  t.after(() => rm(root, {recursive: true, force: true}));
  await mkdir(repository); await mkdir(join(root, 'native-approval/packages/release'), {recursive: true});
  const git = (args: string[]) => execFileSync('git', args, {cwd: repository, encoding: 'utf8'}).trim();
  git(['init', '--quiet']); await writeFile(join(repository, 'original'), 'unchanged\n'); git(['add', 'original']);
  git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'fixture']);
  const manifest = Buffer.from('{"sourceSha":"' + git(['rev-parse', 'HEAD']) + '"}\n');
  const manifestPath = join(root, 'native-approval/packages/release/release.json'); await writeFile(manifestPath, manifest);
  await writeFile(join(root, 'native-approval/source.json'), JSON.stringify({sourceSha: git(['rev-parse', 'HEAD']), manifestSha256: hash(manifest),
    purpose: 'native-approval-acceptance', acceptanceEligible: true, producerJobConclusion: 'success'}));
  const check = collect!.run!.match(/<<'JS'\n([\s\S]*?)\nJS\n/u)![1]
    .replace("'./scripts/packed-client-packages.mjs'", JSON.stringify(new URL('./packed-client-packages.mjs', import.meta.url).href));
  const run = () => spawnSync(process.execPath, ['--input-type=module', '-e', check],
    {cwd: repository, env: {...process.env, RUNNER_TEMP: root}, encoding: 'utf8', timeout: 5000});
  assert.equal(run().status, 0);
  const acceptance = JSON.parse(await readFile(join(root, 'native-approval/source.json'), 'utf8'));
  await writeFile(join(root, 'native-approval/source.json'), JSON.stringify({...acceptance,
    purpose: 'native-approval-cpu-diagnostic', diagnosticOnly: true, acceptanceEligible: false}));
  assert.notEqual(run().status, 0, 'Diagnostic evidence is not formal producer authority');
  await writeFile(join(root, 'native-approval/source.json'), JSON.stringify(acceptance));
  await writeFile(manifestPath, Buffer.concat([manifest, Buffer.from(' ')])); assert.notEqual(run().status, 0);
  await writeFile(manifestPath, manifest); await writeFile(join(repository, 'original'), 'dirty\n');
  assert.notEqual(run().status, 0); git(['checkout', '--', 'original']);
  await writeFile(join(root, 'native-approval/source.json'), JSON.stringify({sourceSha: 'f'.repeat(40), manifestSha256: hash(manifest)}));
  assert.notEqual(run().status, 0);
});

test('ordinary process inspection cannot fall back to Client artifacts when its adapter is missing', () => {
  for (const adapter of [undefined, '', 'node']) {
    const env = {...process.env}; delete env.PACKAGE_ADAPTER;
    if (adapter !== undefined) env.PACKAGE_ADAPTER = adapter;
    const child = spawnSync(process.execPath, ['scripts/ordinary-operation-packages.mjs', 'inspect-process-producer'],
      {env, encoding: 'utf8', timeout: 5000});
    assert.equal(child.status, 1);
    assert.match(child.stderr, /Exact process adapter is required/u);
  }
});

test('ordinary Native installation resolves only fixed artifacts and always closes its registry', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-performance-install-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const manifest = {sourceSha: sha, cohort: {packageVersion: '0.1.0'}};
  let closed = 0, installs = 0;
  type NativeOptions = Parameters<typeof prepareOrdinaryNativePerformanceConsumer>[0];
  const options: Omit<NativeOptions, 'output'> = {packages: join(root, 'packages'), sourceSha: sha,
    verify: async () => manifest as Awaited<ReturnType<NonNullable<NativeOptions['verify']>>>,
    openRegistry: async entries => {
      assert.equal(entries[0].manifest, manifest);
      return {url: 'http://127.0.0.1:12345/', close: async () => {closed++;}} as Awaited<ReturnType<NonNullable<NativeOptions['openRegistry']>>>;
    }, install: async (args, {env}) => {
      installs++;
      assert.deepEqual(args.slice(0, 2), ['install', '-g']);
      assert(args.includes('--ignore-scripts')); assert(args.includes('--no-audit'));
      assert.equal(args.at(-1), 'actql@0.1.0');
      assert.equal(env.npm_config_registry, 'http://127.0.0.1:12345/');
      assert.equal(env.NODE_PATH, undefined);
      assert.match(await readFile(env.npm_config_userconfig!, 'utf8'), /@actql:registry=http:\/\/127\.0\.0\.1:12345\//u);
    }};
  const result = await prepareOrdinaryNativePerformanceConsumer({...options, output: join(root, 'success')});
  assert.equal(result.consumer, join(root, 'success/lib/node_modules/actql'));
  assert.equal(installs, 1); assert.equal(closed, 1);
  await assert.rejects(prepareOrdinaryNativePerformanceConsumer({...options,
    output: join(root, 'failed'), install: async () => {throw new Error('Actual install failure');}}), /Actual install failure/u);
  assert.equal(closed, 2);
  await assert.rejects(prepareOrdinaryNativePerformanceConsumer({...options,
    sourceSha: 'b'.repeat(40), output: join(root, 'foreign')}), /differ/u);
  assert.equal(installs, 1); assert.equal(closed, 2);
});

async function packages(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-performance-artifact-test-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const packed = join(root, 'packed'); await mkdir(packed);
  const tarballs: Record<string, string> = {};
  for (const name of CLIENT_PACKAGES) {
    const dir = join(root, name, 'package'); await mkdir(dir, {recursive: true});
    await writeFile(join(dir, 'package.json'), JSON.stringify({name: `@actql/${name}`, version: '0.0.0-development'}));
    await writeFile(join(dir, 'index.mjs'), '// Synthetic artifact fixture; no product operation.\n');
    const archive = join(packed, `actql-${name}-0.0.0-development.tgz`);
    // Keep this archive limited to the authored fixture payload.
    execFileSync('tar', ['-czf', archive, '-C', join(root, name), 'package'],
      {env: {...process.env, COPYFILE_DISABLE: '1'}});
    tarballs[name] = hash(await readFile(archive));
  }
  await writeFile(join(packed, 'packed-client-packages.json'), JSON.stringify({revision: sha, tarballs}));
  return {root, packages: packed, sourceSha: sha, output: join(root, 'prepared')};
}
async function syntheticInstall(args: readonly string[], cwd: string) {
  assert.deepEqual(args.slice(0, 4), ['install', '--no-audit', '--no-fund', '--no-save']);
  assert.equal(args.length, 9); // Five original tarballs, no pack/build command.
  for (const name of CLIENT_PACKAGES) {
    await cp(join(cwd, '..', `original-${name}`, 'package'), join(cwd, 'node_modules', '@actql', name), {recursive: true});
  }
}
test('existing five tarballs become the collector manifest and a fresh ordinary-install command', async t => {
  const p = await packages(t);
  const result = await prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall});
  const manifest = JSON.parse(await readFile(result.manifestPath) as unknown as string);
  assert.equal(manifest.sourceSha, sha);
  assert.deepEqual(manifest.packages.map((row: {name: string}) => row.name), CLIENT_PACKAGES.map(name => `@actql/${name}`));
  for (const item of manifest.packages) {
    assert.equal(item.files.length, 2); assert(item.files.some((row: {path: string}) => row.path === 'index.mjs'));
  }
  const controls = JSON.parse(await readFile(result.controlsPath) as unknown as string);
  assert.equal(controls.cohortSha256, hash(await readFile(result.manifestPath)));
  assert.equal(controls.sourceSha, sha); assert.equal(controls.load, 'isolated');
  assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodeOperationProtocol('final'))));
  await assert.rejects(prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall}));
});
test('priority consumer controls bind the explicit protocol without inventing experiment observations', async t => {
  for (const mode of ['diagnostic', 'final']) {
    const p = await packages(t);
    const result = await prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall,
      selection: 'priority-transition', mode});
    const controls = JSON.parse(await readFile(result.controlsPath) as unknown as string);
    assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodePriorityProtocol(mode))));
    assert.equal(controls.cohortSha256, hash(await readFile(result.manifestPath)));
    assert.equal(controls.sourceSha, sha);
    for (const key of ['comparison', 'priorityConditions', 'population', 'boundaries']) {
      assert.equal(Object.hasOwn(controls, key), false, `${key} must come from actual observation`);
    }
  }
});
test('managed Run priority controls bind only the selected resource-observation protocol', async t => {
  for (const mode of ['diagnostic', 'final']) {
    const p = await packages(t);
    const result = await prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall,
      selection: 'priority-transition', mode, resourceObservations: 'managed-run-ledger'});
    const controls = JSON.parse(await readFile(result.controlsPath) as unknown as string);
    assert.equal(controls.historyProtocolSha256,
      hash(JSON.stringify(nodePriorityProtocol(mode, 'managed-run-ledger'))));
    assert.notEqual(controls.historyProtocolSha256, hash(JSON.stringify(nodePriorityProtocol(mode))));
    assert.equal(controls.cohortSha256, hash(await readFile(result.manifestPath)));
    assert.equal(controls.sourceSha, sha);
    for (const key of ['comparison', 'priorityConditions', 'population', 'boundaries', 'managedRunObservations']) {
      assert.equal(Object.hasOwn(controls, key), false, `${key} is not issued by protocol selection`);
    }
  }
});

test('selected-row priority controls bind only the requested collection protocol', async t => {
  for (const mode of ['diagnostic', 'final']) {
    for (const resourceObservations of [undefined, 'managed-run-ledger']) {
      const p = await packages(t);
      const result = await prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall,
        selection: 'priority-transition', mode, resourceObservations, rowObservations: 'selected-returned'});
      const controls = JSON.parse(await readFile(result.controlsPath) as unknown as string);
      assert.equal(controls.historyProtocolSha256,
        hash(JSON.stringify(nodePriorityProtocol(mode, resourceObservations, 'selected-returned'))));
      assert.notEqual(controls.historyProtocolSha256,
        hash(JSON.stringify(nodePriorityProtocol(mode, resourceObservations))));
      assert.equal(controls.cohortSha256, hash(await readFile(result.manifestPath)));
      assert.equal(controls.sourceSha, sha);
      for (const key of ['comparison', 'priorityConditions', 'population', 'boundaries',
        'managedRunObservations', 'selectedRowObservations']) {
        assert.equal(Object.hasOwn(controls, key), false, `${key} must come from actual observation`);
      }
    }
  }
});

test('unknown or mixed priority preparation options refuse before installation', async t => {
  for (const options of [
    {selection: 'unknown'}, {mode: 'diagnostic'},
    {selection: 'priority-transition', mode: 'unknown'},
    {selection: 'priority-transition', comparisonPath: 'unused'},
    {resourceObservations: 'managed-run-ledger'},
    {selection: 'priority-transition', resourceObservations: 'unknown'},
    {selection: 'priority-transition', resourceObservations: ''},
    {rowObservations: 'selected-returned'},
    {selection: 'priority-transition', rowObservations: 'unknown'},
    {selection: 'priority-transition', rowObservations: ''},
  ]) {
    const p = await packages(t); let installs = 0;
    await assert.rejects(prepareOrdinaryPerformanceConsumer({...p, ...options,
      install: () => { installs++; }}));
    assert.equal(installs, 0);
    await assert.rejects(readFile(join(p.output, 'controls.json')), {code: 'ENOENT'});
  }
});
test('a missing or corrupted original tarball cannot trigger install or build fallback', async t => {
  for (const corrupt of [false, true]) {
    const p = await packages(t); let installs = 0;
    const path = join(p.packages, 'actql-node-0.0.0-development.tgz');
    if (corrupt) await writeFile(path, 'changed'); else await rm(path);
    await assert.rejects(prepareOrdinaryPerformanceConsumer({...p, install: () => { installs++; }}));
    assert.equal(installs, 0);
  }
});
test('foreign source and altered installed payloads refuse instead of qualifying another cohort', async t => {
  const p = await packages(t);
  await assert.rejects(prepareOrdinaryPerformanceConsumer({...p, sourceSha: 'b'.repeat(40), install: syntheticInstall}));
  await assert.rejects(prepareOrdinaryPerformanceConsumer({...p, install: async (args, cwd) => {
    await syntheticInstall(args, cwd);
    await writeFile(join(cwd, 'node_modules/@actql/node/index.mjs'), 'changed');
  }}));
});

test('CLI uses an unchanged checkout and actual default npm installation of only retained synthetic tarballs', async t => {
  const p = await packages(t), repository = join(p.root, 'checkout');
  await mkdir(repository);
  execFileSync('git', ['init', '-q'], {cwd: repository});
  execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', 'test: synthetic source'], {cwd: repository});
  const source = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim();
  const file = join(p.packages, 'packed-client-packages.json');
  const manifest = JSON.parse(await readFile(file) as unknown as string); manifest.revision = source;
  await writeFile(file, JSON.stringify(manifest));
  const script = fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url));
  const run = (candidate: string) => spawnSync(process.execPath, [script, 'prepare', p.packages, candidate, p.output], {
    cwd: repository, env: {...process.env, npm_config_cache: join(p.root, 'npm-cache')},
    encoding: 'utf8', timeout: 30_000,
  });
  const foreign = run(sha); assert.notEqual(foreign.status, 0);
  assert.match(foreign.stderr, /Performance checkout differs/u);
  const installed = run(source); assert.equal(installed.status, 0, installed.stderr);
  assert.equal(JSON.parse(await readFile(join(p.output, 'consumer/node_modules/@actql/node/package.json')) as unknown as string).name, '@actql/node');
  assert.equal(execFileSync('git', ['status', '--porcelain'], {cwd: repository, encoding: 'utf8'}), '');
});
test('priority CLI prepares the tested protocol from retained synthetic tarballs', async t => {
  const p = await packages(t), repository = join(p.root, 'checkout');
  await mkdir(repository);
  execFileSync('git', ['init', '-q'], {cwd: repository});
  execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', 'test: synthetic source'], {cwd: repository});
  const source = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim();
  const file = join(p.packages, 'packed-client-packages.json');
  const manifest = JSON.parse(await readFile(file) as unknown as string); manifest.revision = source;
  await writeFile(file, JSON.stringify(manifest));
  const script = fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url));
  const argv = [script, 'prepare', p.packages, source, p.output,
    '--selection', 'priority-transition', '--mode', 'diagnostic'];
  const options = {cwd: repository, env: {...process.env, npm_config_cache: join(p.root, 'npm-cache')},
    encoding: 'utf8' as const, timeout: 30_000};
  const duplicate = spawnSync(process.execPath, [...argv, '--mode', 'final'], options);
  assert.notEqual(duplicate.status, 0);
  assert.match(duplicate.stderr, /Unknown or duplicate preparation option/u);
  const result = spawnSync(process.execPath, argv, options);
  assert.equal(result.status, 0, result.stderr);
  const controls = JSON.parse(await readFile(join(p.output, 'controls.json')) as unknown as string);
  assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodePriorityProtocol('diagnostic'))));
  assert.equal(controls.sourceSha, source);
  assert.equal(Object.hasOwn(controls, 'comparison'), false);
  assert.equal(Object.hasOwn(controls, 'priorityConditions'), false);
  assert.equal(execFileSync('git', ['status', '--porcelain'], {cwd: repository, encoding: 'utf8'}), '');
});

test('managed Run priority CLI binds the same option and rejects duplicate selection', async t => {
  const p = await packages(t), repository = join(p.root, 'checkout');
  await mkdir(repository);
  execFileSync('git', ['init', '-q'], {cwd: repository});
  execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', 'test: synthetic source'], {cwd: repository});
  const source = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim();
  const file = join(p.packages, 'packed-client-packages.json');
  const manifest = JSON.parse(await readFile(file) as unknown as string); manifest.revision = source;
  await writeFile(file, JSON.stringify(manifest));
  const script = fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url));
  const argv = [script, 'prepare', p.packages, source, p.output,
    '--selection', 'priority-transition', '--mode', 'diagnostic',
    '--resource-observations', 'managed-run-ledger'];
  const options = {cwd: repository, env: {...process.env, npm_config_cache: join(p.root, 'npm-cache')},
    encoding: 'utf8' as const, timeout: 30_000};
  const duplicate = spawnSync(process.execPath, [...argv, '--resource-observations', 'managed-run-ledger'], options);
  assert.notEqual(duplicate.status, 0);
  assert.match(duplicate.stderr, /Unknown or duplicate preparation option/u);
  const result = spawnSync(process.execPath, argv, options);
  assert.equal(result.status, 0, result.stderr);
  const controls = JSON.parse(await readFile(join(p.output, 'controls.json')) as unknown as string);
  assert.equal(controls.historyProtocolSha256,
    hash(JSON.stringify(nodePriorityProtocol('diagnostic', 'managed-run-ledger'))));
  assert.equal(controls.sourceSha, source);
  assert.equal(Object.hasOwn(controls, 'managedRunObservations'), false);
  assert.equal(Object.hasOwn(controls, 'population'), false);
  assert.equal(execFileSync('git', ['status', '--porcelain'], {cwd: repository, encoding: 'utf8'}), '');
});

test('selected-row priority CLI forwards the exact option with and without managed Run capture', async t => {
  for (const resourceObservations of [undefined, 'managed-run-ledger']) {
    const p = await packages(t), repository = join(p.root, 'checkout');
    await mkdir(repository);
    execFileSync('git', ['init', '-q'], {cwd: repository});
    execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
      '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', 'test: synthetic source'], {cwd: repository});
    const source = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim();
    const file = join(p.packages, 'packed-client-packages.json');
    const manifest = JSON.parse(await readFile(file) as unknown as string); manifest.revision = source;
    await writeFile(file, JSON.stringify(manifest));
    const script = fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url));
    const argv = [script, 'prepare', p.packages, source, p.output,
      '--selection', 'priority-transition', '--mode', 'diagnostic',
      '--row-observations', 'selected-returned',
      ...(resourceObservations ? ['--resource-observations', resourceObservations] : [])];
    const options = {cwd: repository, env: {...process.env, npm_config_cache: join(p.root, 'npm-cache')},
      encoding: 'utf8' as const, timeout: 30_000};
    const duplicate = spawnSync(process.execPath, [...argv, '--row-observations', 'selected-returned'], options);
    assert.notEqual(duplicate.status, 0);
    assert.match(duplicate.stderr, /Unknown or duplicate preparation option/u);
    const result = spawnSync(process.execPath, argv, options);
    assert.equal(result.status, 0, result.stderr);
    const controls = JSON.parse(await readFile(join(p.output, 'controls.json')) as unknown as string);
    assert.equal(controls.historyProtocolSha256,
      hash(JSON.stringify(nodePriorityProtocol('diagnostic', resourceObservations, 'selected-returned'))));
    assert.equal(controls.sourceSha, source);
    for (const key of ['managedRunObservations', 'selectedRowObservations', 'population']) {
      assert.equal(Object.hasOwn(controls, key), false);
    }
    assert.equal(execFileSync('git', ['status', '--porcelain'], {cwd: repository, encoding: 'utf8'}), '');
  }
});

test('controlled performance check consumes existing artifacts and cannot omit failed or missing raw assessment', () => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const ci = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
  assert.deepEqual(ci.jobs['performance-matrix'].with, {
    'native-approval-only': '${{ inputs.performance_native_approval_only }}',
    'native-approval-runner': '${{ inputs.performance_native_approval_runner }}',
    'priority-node-mode': '${{ inputs.performance_priority_node_mode }}',
    'priority-python-mode': '${{ inputs.performance_priority_python_mode }}',
    'package-run-id': '${{ inputs.performance_package_run_id }}',
    'package-artifact-id': '${{ inputs.performance_package_artifact_id }}',
    'native-package-run-id': '${{ inputs.performance_native_package_run_id }}',
    'native-package-artifact-id': '${{ inputs.performance_native_package_artifact_id }}',
    'native-package-producer-job': "${{ fromJSON(inputs.performance_process_package_jobs || '{}').native || '' }}",
    'python-package-run-id': '${{ inputs.performance_python_package_run_id }}',
    'python-package-artifact-id': '${{ inputs.performance_python_package_artifact_id }}',
    'python-package-producer-job': "${{ fromJSON(inputs.performance_process_package_jobs || '{}').python || '' }}",
  });
  const actions = verificationInventory({workflowText: JSON.stringify({jobs: {lint: ci.jobs.lint}}),
    packageText: readFileSync(new URL('../package.json', import.meta.url), 'utf8')}).actions;
  for (const file of ['scripts/ordinary-operation-packages.test.mjs', 'scripts/packed-provider-ai-sdk.test.mjs',
    'scripts/benchmark-node-operations.test.mjs', 'scripts/benchmark-node-process-operations.test.mjs',
    'scripts/benchmark-node-boundaries.test.mjs', 'scripts/operation-performance.test.mjs',
    'scripts/operation-performance-policy.test.mjs', 'scripts/native-approval-performance.test.mjs',
    'scripts/native-approval-cpu-diagnostic.test.mjs', 'scripts/node-wait-cpu-diagnostic.test.mjs']) {
    const action = actions.find(value => value.origin === 'workflow' && value.job === 'lint' &&
      value.invocation?.kind === 'node-test' && value.invocation.argv.includes(file));
    assert(action, `Required performance regression is absent: ${file}`);
    assert.equal(action.condition.continueOnError, false);
    if (file.includes('policy') || file.includes('native-approval') || file.includes('node-wait')) {
      const condition = ((action as WorkflowOutput).condition.step ?? 'true').replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
        .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_: string, key: string) => `needs[${JSON.stringify(key)}]`);
      assert(!/\b(?:always|failure|cancelled)\s*\(/u.test(condition));
      for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
        assert.equal(runInNewContext(condition, {needs: {'select-targets': {outputs: {profile}}}}, {timeout: 100}),
          profile !== 'documentation', file + ':' + profile);
    }
  }
  const job = workflow.jobs['ordinary-operations'];
  assert.equal(job.permissions!.actions, 'read');
  const inspect = job.steps.findIndex(s => s.name === 'Validate the original normal package producer');
  const download = job.steps.findIndex(s => s.name === 'Reuse the exact existing normal package artifact');
  const prepare = job.steps.findIndex(s => s.name === 'Install a fresh ordinary consumer without a producer fallback');
  const baseline = job.steps.findIndex(s => s.name === 'Measure the same-machine local SQLite diagnostic baseline');
  const calibrate = job.steps.findIndex(s => s.name === 'Freeze the baseline-only comparison before candidate measurements');
  const measure = job.steps.findIndex(s => s.name === 'Measure completed public operations from the installed cohort');
  const boundary = job.steps.findIndex(s => s.name === 'Check selected Result material integrity using the installed cohort');
  const assess = job.steps.findIndex(s => s.name === 'Require measured latency and structural release evidence');
  assert(inspect < download && download < baseline && baseline < calibrate && calibrate < prepare && prepare < measure && measure < assess);
  assert(prepare < boundary && boundary < measure);
  assert(job.steps[boundary].run!.includes('scripts/benchmark-node-boundaries.mjs'));
  assert(job.steps[boundary].run!.includes('--manifest "$RUNNER_TEMP/ordinary-operation/packages/ordinary-operation-packages.json"'));
  assert(job.steps[boundary].run!.includes('--consumer "$RUNNER_TEMP/ordinary-operation/prepared/consumer"'));
  assert(job.steps[boundary].run!.includes('--controls "$RUNNER_TEMP/ordinary-operation/prepared/controls.json"'));
  assert(job.steps[boundary].run!.includes('--output "$RUNNER_TEMP/ordinary-operation/measurement/used-material"'));
  assert(job.steps[boundary].run!.endsWith('--mode final\n'));
  assert.equal(job.steps[boundary]['continue-on-error'], undefined);
  assert(job.steps[baseline].run!.includes('--warm-samples 100 --cold-samples 5 --load isolated'));
  assert(job.steps[calibrate].run!.includes('--calibrate-sqlite'));
  assert(job.steps[prepare].run!.endsWith('--comparison "$RUNNER_TEMP/ordinary-operation/comparison.json"'));
  assert.equal(job.steps[download].with!['artifact-ids'], '${{ inputs.package-artifact-id }}');
  assert.equal(job.steps[assess].if, 'always()');
  assert.equal(job.steps[assess]['continue-on-error'], undefined);
  assert.equal(job.steps[measure]['continue-on-error'], undefined);
  assert(job.steps[measure].run!.endsWith('--mode final\n'));
  assert(job.steps[assess].run!.includes('scripts/operation-performance.mjs --input'));
  const upload = job.steps.at(-1); assert.equal(upload!.if, 'always()');
  assert(upload!.with!.path.includes('/measurement/*/*.jsonl'));
  assert(upload!.with!.path.includes('/sqlite/sqlite-baseline.json'));
  assert(upload!.with!.path.includes('/comparison.json'));
  const cold = job.steps.findIndex(s => s.name === 'Measure existing-state reads in new processes');
  const init = job.steps.findIndex(s => s.name === 'Measure first initialization in distinct new states');
  const combine = job.steps.findIndex(s => s.name === 'Bind actual reports to the same cohort and raw samples');
  assert(measure < cold && cold < init && init < combine && combine < assess);
  for (const index of [cold, init]) {
    assert(job.steps[index].run!.includes('scripts/benchmark-node-process-operations.mjs'));
    assert.equal(job.steps[index]['continue-on-error'], undefined);
    assert(job.steps[index].run!.includes('--consumer "$RUNNER_TEMP/ordinary-operation/prepared/consumer"'));
  }
  assert(job.steps[cold].run!.includes('--operation cold-existing'));
  assert(job.steps[init].run!.includes('--operation first-init'));
  assert.equal(job.steps[combine].if, 'always()');
  assert(!job.steps.some(s => /setup-toolchain|setup-moonbit/u.test(s.uses ?? '')));
  // Reading checkoutState from the package module is not invoking its producer.
  assert(!job.steps.some(s => /\b(?:npm pack|moon build|node (?:\.\/)?scripts\/packed-client-packages\.mjs)\b/u.test(s.run ?? '')));
});

test('ordinary platform assessment rejects missing, failed and skipped public collectors', () => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const names = ['ordinary-operations', 'ordinary-native', 'ordinary-python'];
  const job = workflow.jobs['ordinary-platform-assessment'];
  assert(job, 'Required public Node, Native and Python assessment is missing');
  assert.deepEqual(job.needs, names);
  assert(job.if!.includes('always()'));
  const step = job.steps.find(value => value.env?.RESULTS === '${{ toJSON(needs) }}');
  assert(step, 'Assessment must consume the actual collector job results');
  assert.equal(step['continue-on-error'], undefined);
  const run = (results: object) => spawnSync('bash', ['-eo', 'pipefail', '-c', step.run!], {
    encoding: 'utf8', env: {...process.env, RESULTS: JSON.stringify(results)},
    timeout: 5000, maxBuffer: 65536,
  });
  const complete = Object.fromEntries(names.map(name => [name, {result: 'success', outputs: {'source-sha': sha}}]));
  assert.equal(run(complete).status, 0);
  for (const name of names) {
    for (const result of ['failure', 'cancelled', 'skipped', 'in_progress', undefined]) {
      const child = run({...complete, [name]: {result}});
      assert.equal(child.status, 1, `${name}: ${result}\n${child.stdout}\n${child.stderr}`);
    }
    const missing = {...complete}; delete missing[name];
    assert.equal(run(missing).status, 1, `Missing ${name} must not pass`);
  }
  for (const name of names) {
    for (const value of [undefined, '', 'f'.repeat(40)]) {
      assert.equal(run({...complete, [name]: {result: 'success', outputs: {'source-sha': value}}}).status, 1);
    }
  }
  assert.equal(run({}).status, 1);
  assert.equal(run({...complete, unrelated: {result: 'success'}}).status, 1);
});

test('ordinary process producer names stay empty on non-performance entry without invented jobs', () => {
  const ci = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
  for (const adapter of ['native', 'python'] as const) {
    const expression = ci.jobs['performance-matrix'].with![`${adapter}-package-producer-job`].slice(3, -2);
    for (const inputs of [{}, {performance_process_package_jobs: ''}, {performance_process_package_jobs: '{}'}]) {
      assert.equal(runInNewContext(expression, {inputs, fromJSON: JSON.parse}, {timeout: 100}), '');
    }
    assert.equal(runInNewContext(expression, {inputs: {performance_process_package_jobs: '{"native":"actual Native job","python":"actual Python job"}'},
      fromJSON: JSON.parse}, {timeout: 100}), `actual ${adapter === 'native' ? 'Native' : 'Python'} job`);
  }
});

test('ordinary platform assessment depends on real required artifact collectors', () => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  for (const name of workflow.jobs['ordinary-platform-assessment'].needs!) {
    const job = workflow.jobs[name];
    assert(job, `Missing ordinary platform collector: ${name}`);
    assert.equal(job['continue-on-error'], undefined);
    assert(job.steps.some(step => step.uses?.startsWith('actions/download-artifact@')),
      `${name} must reuse an actual artifact`);
    assert(!job.steps.some(step => /\b(?:moon build|npm pack|pip wheel)\b/u.test(step.run ?? '')),
      `${name} must not replace missing artifacts with a producer`);
    assert(job.steps.some(step => step.if === 'always()' &&
      step.uses?.startsWith('actions/upload-artifact@')), `${name} must retain failed and incomplete evidence`);
  }
});

test('ordinary process jobs execute the tested collector contract and retain assessment failure', async t => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const root = await mkdtemp(join(tmpdir(), 'actql-platform-command test-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const bin = join(root, 'bin'); await mkdir(bin);
  for (const executable of ['python3', 'node']) {
    const path = join(bin, executable);
    await writeFile(path, `#!${process.execPath}\nrequire('node:fs').writeFileSync(process.env.ARGV, JSON.stringify(process.argv.slice(2)));process.exit(1);\n`);
    await chmod(path, 0o755);
  }
  for (const adapter of ['native', 'python'] as const) {
    const job = workflow.jobs[`ordinary-${adapter}`];
    assert.deepEqual(job.strategy!.matrix.operation, adapter === 'native'
      ? ['first-init', 'cold-existing', 'native-operations'] : ['first-init', 'cold-existing', 'warm-select', 'warm-result', 'warm-status']);
    const collect = job.steps.find(step => step.run?.includes('scripts/benchmark-ordinary-processes.py'));
    const assess = job.steps.find(step => step.run?.includes('scripts/operation-performance.mjs --input'));
    assert.equal(collect!.if, adapter === 'native' ? "matrix.operation != 'native-operations'" : undefined);
    assert.equal(assess!.if, adapter === 'native' ? "always() && matrix.operation != 'native-operations'" : 'always()');
    assert.equal(assess!['continue-on-error'], undefined);
    const env = {...process.env, PATH: `${bin}:${process.env.PATH}`, RUNNER_TEMP: root,
      GITHUB_SHA: 'f'.repeat(40), PACKAGE_BUILD_SOURCE_SHA: sha, ARGV: join(root, `${adapter}.json`)};
    const body = collect!.run!.replaceAll('${{ matrix.operation }}', 'cold-existing')
      .replaceAll('${{ steps.consumer.outputs.path }}', join(root, 'site-packages'));
    const child = spawnSync('bash', ['-eo', 'pipefail', '-c', body], {env, encoding: 'utf8', timeout: 5000});
    assert.equal(child.status, 1, child.stderr);
    const args = JSON.parse(await readFile(env.ARGV, 'utf8'));
    assert.deepEqual(args.slice(0, 5), ['-I', '-B', 'scripts/benchmark-ordinary-processes.py', '--adapter', adapter]);
    assert.equal(args[args.indexOf('--source') + 1], sha);
    assert.equal(args[args.indexOf('--operation') + 1], 'cold-existing');
    assert.equal(args[args.indexOf('--mode') + 1], 'final');
    assert.equal(args[args.indexOf('--consumer') + 1], adapter === 'native'
      ? join(root, 'ordinary-native/consumer/lib/node_modules/actql') : join(root, 'site-packages'));
    if (adapter === 'python') assert.equal(args[args.indexOf('--venv') + 1], join(root, 'ordinary-python/venv'));
    const assessed = spawnSync('bash', ['-eo', 'pipefail', '-c', assess!.run!], {env, encoding: 'utf8', timeout: 5000});
    assert.equal(assessed.status, 1, assessed.stderr);
    assert.equal(JSON.parse(await readFile(env.ARGV, 'utf8'))[0], 'scripts/operation-performance.mjs');
  }
  const entry = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
  // GitHub.com workflow_dispatch supports 25 inputs, matching the priority lane's check.
  // https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onworkflow_dispatchinputs
  assert(Object.keys(entry.on!.workflow_dispatch.inputs).length <= 25);
  for (const adapter of ['native', 'python'] as const) {
    const originalProducer = ordinaryBuildProvenance(adapter);
    assert.doesNotThrow(() => validatePerformanceProcessPackageProducer(originalProducer));
    for (const key of ['run-id', 'artifact-id', 'producer-job'] as const) {
      const input = workflow.on!.workflow_call.inputs[`${adapter}-package-${key}`];
      assert.equal(input.required, false);
      // Native-only approval does not need unrelated Python artifacts. The
      // ordinary Python job still authenticates every original producer field.
      assert.equal(input.default, '');
      assert(entry.jobs['performance-matrix'].with![`${adapter}-package-${key}`]);
      const field = {'run-id': 'runId', 'artifact-id': 'artifactId', 'producer-job': 'producerJob'}[key];
      assert.throws(() => validatePerformanceProcessPackageProducer({
        ...originalProducer, [field]: '',
      }));
    }
    for (const nativeOnly of [false, true]) {
      assert.equal(runInNewContext(workflow.jobs[`ordinary-${adapter}`].if!.slice(3, -2), {
        github: {event: {repository: {visibility: 'public', private: false}}},
        inputs: {'native-approval-only': nativeOnly}, toJSON: JSON.stringify,
      }, {timeout: 100}), !nativeOnly);
    }
  }
});

test('Native operation artifact row selects its actual collector and refuses missing or failed evidence', async t => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const job = workflow.jobs['ordinary-native'];
  const collectors = job.steps.filter(step => step.run?.includes('scripts/benchmark-ordinary-processes.py'));
  const assessors = job.steps.filter(step => step.run?.includes('scripts/operation-performance.mjs --'));
  for (const operation of job.strategy!.matrix.operation) {
    const selected = (steps: readonly WorkflowStep[]) => steps.filter(step => runInNewContext(step.if ?? 'true', {
      matrix: {operation}, always: () => true,
    }, {timeout: 100}));
    assert.equal(selected(collectors).length, 1);
    assert.equal(selected(assessors).length, 1);
    assert.equal(selected(collectors)[0].run!.includes('--selection native-operations'), operation === 'native-operations');
    assert.equal(selected(assessors)[0].run!.includes('--native-operations'), operation === 'native-operations');
    assert(selected(assessors)[0].if!.startsWith('always()'));
  }
  const collect = collectors.find(step => step.run!.includes('--selection native-operations'));
  const assess = assessors.find(step => step.run!.includes('--native-operations'));
  assert.equal(collect!['continue-on-error'], undefined);
  assert.equal(assess!['continue-on-error'], undefined);
  const root = await mkdtemp(join(tmpdir(), 'actql-native-operation-command-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const bin = join(root, 'bin'); await mkdir(bin);
  for (const executable of ['python3', 'node']) {
    const path = join(bin, executable);
    await writeFile(path, `#!${process.execPath}\nrequire('node:fs').writeFileSync(process.env.ARGV, JSON.stringify(process.argv.slice(2)));process.exit(Number(process.env.COMMAND_STATUS));\n`);
    await chmod(path, 0o755);
  }
  const env = {...process.env, PATH: `${bin}:${process.env.PATH}`, RUNNER_TEMP: root,
    GITHUB_SHA: 'f'.repeat(40), PACKAGE_BUILD_SOURCE_SHA: sha, ARGV: join(root, 'args.json'), COMMAND_STATUS: '1'};
  const run = (step: WorkflowStep) => spawnSync('bash', ['-eo', 'pipefail', '-c', step.run!], {env, encoding: 'utf8', timeout: 5000});
  const collected = run(collect!); assert.equal(collected.status, 1, collected.stderr);
  const args = JSON.parse(await readFile(env.ARGV, 'utf8'));
  assert.deepEqual(args.slice(0, 5), ['-I', '-B', 'scripts/benchmark-ordinary-processes.py', '--adapter', 'native']);
  const expected = {
    '--manifest': join(root, 'ordinary-native/packages/release.json'),
    '--consumer': join(root, 'ordinary-native/consumer/lib/node_modules/actql'),
    '--source': sha, '--selection': 'native-operations', '--mode': 'final', '--load': 'isolated',
    '--output': join(root, 'ordinary-native/measurement'),
  };
  for (const [flag, value] of Object.entries(expected)) assert.equal(args[args.indexOf(flag) + 1], value);
  assert(!args.includes('--operation'));
  const assessed = run(assess!); assert.equal(assessed.status, 1, assessed.stderr);
  assert.deepEqual(JSON.parse(await readFile(env.ARGV, 'utf8')), ['scripts/operation-performance.mjs',
    '--native-operations', join(root, 'ordinary-native/measurement/measurements.json'),
    '--output', join(root, 'ordinary-native/assessment.json')]);
  // Execute the real assessor with absent raw measurements: missing evidence cannot pass the lane.
  const missing = spawnSync(process.execPath, ['scripts/operation-performance.mjs',
    '--native-operations', join(root, 'missing.json'), '--output', join(root, 'missing-assessment.json')], {
    cwd: fileURLToPath(new URL('..', import.meta.url)), encoding: 'utf8', timeout: 5000,
  });
  assert.notEqual(missing.status, 0);
  assert.match(missing.stderr, /ENOENT|missing/iu);
});

test('ordinary Python setup validates original wheels before offline binary-only installation', async t => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
  const step = workflow.jobs['ordinary-python'].steps.find(step => step.id === 'consumer');
  const source = step!.run!.split("<<'PYTHON'\n")[1].split('\nPYTHON')[0];
  const root = await mkdtemp(join(tmpdir(), 'actql-python-performance-setup-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const packages = join(root, 'ordinary-python/packages'); await mkdir(join(packages, 'wheels'), {recursive: true});
  const wheels = [];
  for (const distribution of ['actql', 'actql-sdk', 'actql-local-runtime']) {
    const file = `${distribution}.whl`, bytes = Buffer.from(`Explicit synthetic ${distribution} wheel metadata fixture`);
    await writeFile(join(packages, 'wheels', file), bytes);
    wheels.push({distribution, file, bytes: bytes.length, sha256: hash(bytes)});
  }
  const manifest = {source_sha: sha, package_version: '0.1.0', wheels};
  const path = join(packages, 'cohort.json'); await writeFile(path, JSON.stringify(manifest));
  const log = join(root, 'commands.json'), output = join(root, 'outputs');
  const harness = `import json,os,subprocess\nfrom unittest.mock import patch\ncommands=[]\ndef run(args,check):\n commands.append(args)\nclass Result: pass\ntry:\n with patch.object(subprocess,'run',run),patch.object(subprocess,'check_output',return_value='/explicit/synthetic/site-packages\\n'):\n  exec(compile(${JSON.stringify(source)},'<actual-workflow-python-setup>','exec'))\nfinally:\n open(os.environ['COMMAND_LOG'],'w').write(json.dumps(commands))\n`;
  const run = () => spawnSync(process.env.ACTQL_PYTHON ?? 'python3', ['-I', '-B', '-c', harness], {
    env: {...process.env, RUNNER_TEMP: root, GITHUB_SHA: 'f'.repeat(40), PACKAGE_BUILD_SOURCE_SHA: sha, GITHUB_OUTPUT: output, COMMAND_LOG: log},
    encoding: 'utf8', timeout: 10000,
  });
  let child = run(); assert.equal(child.status, 0, child.stderr);
  const commands = JSON.parse(await readFile(log, 'utf8'));
  assert.equal(commands.length, 2);
  assert.deepEqual(commands[0].slice(1, 4), ['-m', 'venv', '--symlinks']);
  const pip = commands[1];
  for (const flag of ['--no-index', '--only-binary=:all:', '--no-compile', '--no-cache-dir']) assert(pip.includes(flag));
  assert.equal(pip.at(-1), 'actql==0.1.0');
  assert.equal(pip[pip.indexOf('--find-links') + 1], join(packages, 'wheels'));
  await writeFile(path, JSON.stringify({...manifest, source_sha: 'b'.repeat(40)}));
  child = run(); assert.notEqual(child.status, 0); assert.deepEqual(JSON.parse(await readFile(log, 'utf8')), []);
  await writeFile(path, JSON.stringify(manifest));
  await writeFile(join(packages, 'wheels', wheels[0].file), 'changed');
  child = run(); assert.notEqual(child.status, 0); assert.deepEqual(JSON.parse(await readFile(log, 'utf8')), []);
});

async function reports(t: TestContext, comparison?: {baseline: {environment?: unknown}; profile: ReturnType<typeof calibrateSqliteComparisonProfile>}) {
  const root = await mkdtemp(join(tmpdir(), 'actql-performance-report-test-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  await mkdir(join(root, 'prepared')); await mkdir(join(root, 'packages'));
  const manifest = JSON.stringify({sourceSha: sha, packages: []});
  await writeFile(join(root, 'packages/ordinary-operation-packages.json'), manifest);
  const controls = {sourceSha: sha, cohortSha256: hash(manifest),
    environment: comparison?.baseline.environment ?? {synthetic: true}, load: 'isolated',
    ...(comparison ? {comparison} : {}),
    historyProtocolSha256: hash(JSON.stringify(nodeOperationProtocol('final')))};
  await writeFile(join(root, 'prepared/controls.json'), JSON.stringify(controls));
  const binding = {cohortSha256: controls.cohortSha256,
    environmentSha256: hash(JSON.stringify(controls.environment)), historyProtocolSha256: controls.historyProtocolSha256};
  async function add(family: string, operations: readonly string[]) {
    const directory = join(root, 'measurement', family); await mkdir(directory, {recursive: true});
    type RawSeries = {operation: string; mode: string; cohortSha256: string; fixtureSha256?: string; query?: MutableQuery;
      samples: {iteration: number;wallNs: number;synthetic: boolean;fixtureSha256?: string;completed?: boolean;verified?: boolean}[]};
    const latency: RawSeries[] = operations.map(operation => ({operation, mode: 'final', ...binding, samples: []}));
    const report = {sourceSha: sha, mode: 'final', ...binding, latency,
      ...(family === 'warm' && comparison ? {comparison: structuredClone(comparison)} : {}),
      functional: {...binding, rows: [] as {operation: string;completed?: boolean;expectedSha256?: string;actualSha256?: string}[]}, installedPayloadsUnchanged: true,
      cleanup: (family === 'warm' ? {closed: true} : {allChildrenExited: true, allOriginalClientsClosed: true}) as {
        closed?: boolean; allChildrenExited?: boolean; allOriginalClientsClosed?: boolean; failure?: {message: string}}} as
      typeof binding & {sourceSha: string;mode: string;latency: RawSeries[];comparison?: typeof comparison;
        functional: typeof binding & {rows: {operation: string;completed?: boolean;expectedSha256?: string;actualSha256?: string}[]};
        installedPayloadsUnchanged?: boolean;firstFailure?: {message: string};packageFailure?: string;
        cleanup: {closed?: boolean;allChildrenExited?: boolean;allOriginalClientsClosed?: boolean;failure?: {message: string}}};
    for (const series of latency) {
      const query = nodeWarmSmallQueryFixtures.find(fixture => fixture.operation === series.operation);
      if (query) Object.assign(series, {query: structuredClone(query), fixtureSha256: hash(JSON.stringify(query))});
      series.samples.push({iteration: 0, wallNs: 1, synthetic: true,
        ...(query ? {fixtureSha256: series.fixtureSha256} : {})});
    }
    const save = async () => {
      await writeFile(join(directory, 'measurements.json'), JSON.stringify(report));
      await writeFile(join(directory, 'samples.jsonl'), latency.flatMap(series =>
        series.samples.map(sample => JSON.stringify({operation: series.operation, ...sample}))).join('\n') + '\n');
    };
    await save(); return {report, directory, save};
  }
  async function addBoundary(outcome = 'rejected') {
    const directory = join(root, 'measurement', 'used-material'); await mkdir(directory, {recursive: true});
    // Synthetic collector report only; no product operation or fault injection.
    const observedBoundary = {case: 'used-row-tamper', outcome,
      ...(outcome === 'rejected' ? {error: {code: 'ClientHostFailure', message: 'refused'}} : {actualSha256: hash('changed')})};
    const report = {sourceSha: sha, ...binding, mode: 'final', historyProtocol: nodeOperationProtocol('final'),
      boundaries: {...binding, rows: [observedBoundary]}, observedBoundary,
      cleanup: {closed: true}, installedPayloadsUnchanged: true, latencyMeasured: false,
      selectedBoundaryPassed: outcome === 'rejected', fullAcceptance: false};
    const save = () => writeFile(join(directory, 'boundaries.json'), JSON.stringify(report));
    await save(); return {report, directory, save};
  }
  return {root, add, addBoundary};
}

test('selected boundary aggregation preserves exact observation and leaves unmeasured gates incomplete', async t => {
  const p = await reports(t), original = await p.addBoundary();
  const before = await readFile(join(original.directory, 'boundaries.json'));
  const combined = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(combined.boundaries, original.report.boundaries);
  assert.deepEqual(combined.latency, []); assert.deepEqual(combined.functional.rows, []);
  assert.equal(combined.collectors[0].family, 'used-material');
  assert.equal(combined.collectors[0].reportSha256, hash(before));
  const assessed = assessPerformanceEvidence(combined);
  assert.equal(assessed.status, 'incomplete');
  assert.equal(assessed.gates.boundaries.missing.includes('used-row-tamper'), false);
  assert(assessed.gates.boundaries.missing.includes('commit-unknown'));
  assert.deepEqual(await readFile(join(original.directory, 'boundaries.json')), before);
  const failed = await reports(t); await failed.addBoundary('succeeded');
  const bad = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(failed.root)) as unknown as string);
  assert.equal(assessPerformanceEvidence(bad).status, 'failed');
  assert.equal(bad.boundaries.rows[0].outcome, 'succeeded');
});

test('selected boundary aggregation refuses foreign attribution, hidden observations and incomplete cleanup or package proof', async t => {
  type BoundaryReport = Awaited<ReturnType<Awaited<ReturnType<typeof reports>>['addBoundary']>>['report'];
  type ModifiedBoundary = Omit<BoundaryReport, 'historyProtocol' | 'cleanup' | 'installedPayloadsUnchanged'> & {
    historyProtocol: Partial<BoundaryReport['historyProtocol']>;
    cleanup?: {closed?: boolean; failure?: {message: string}}; installedPayloadsUnchanged?: boolean;
    firstFailure?: {message: string}; packageFailure?: {message: string};
  };
  for (const mutate of [(r: ModifiedBoundary) => {r.sourceSha = 'b'.repeat(40);},
    ...(['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const).flatMap(key => [
      (r: ModifiedBoundary) => {r[key] = 'b'.repeat(64);}, (r: ModifiedBoundary) => {r.boundaries[key] = 'b'.repeat(64);}]),
    (r: ModifiedBoundary) => {delete r.historyProtocol.boundaries;}, (r: ModifiedBoundary) => {r.mode = 'diagnostic';},
    (r: ModifiedBoundary) => {r.firstFailure = {message: 'failed seed'};}, (r: ModifiedBoundary) => {r.packageFailure = {message: 'changed'};},
    (r: ModifiedBoundary) => {r.cleanup!.closed = false;}, (r: ModifiedBoundary) => {delete r.cleanup;}, (r: ModifiedBoundary) => {r.cleanup!.failure = {message: 'close'};},
    (r: ModifiedBoundary) => {delete r.installedPayloadsUnchanged;}, (r: ModifiedBoundary) => {r.latencyMeasured = true;},
    (r: ModifiedBoundary) => {r.boundaries.rows = [];}, (r: ModifiedBoundary) => {r.boundaries.rows.push(r.observedBoundary);},
    (r: ModifiedBoundary) => {r.boundaries.rows[0].case = 'foreign-cache';},
    (r: ModifiedBoundary) => {r.observedBoundary = {...r.observedBoundary, outcome: 'succeeded'};},
    (r: ModifiedBoundary) => {r.selectedBoundaryPassed = false;}]) {
    const p = await reports(t), original = await p.addBoundary(); mutate(original.report); await original.save();
    const before = await readFile(join(original.directory, 'boundaries.json'));
    await assert.rejects(combineOrdinaryPerformanceMeasurements(p.root));
    await assert.rejects(readFile(join(p.root, 'measurements.json')), {code: 'ENOENT'});
    assert.deepEqual(await readFile(join(original.directory, 'boundaries.json')), before);
  }
});

test('baseline CLI and consumer binding freeze diagnostic history without issuing public acceptance', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-sqlite-policy-test-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const baseline = syntheticSQLiteBaseline(), input = join(root, 'baseline.json'), output = join(root, 'comparison.json');
  await writeFile(input, JSON.stringify(baseline));
  const script = fileURLToPath(new URL('./operation-performance.mjs', import.meta.url));
  const result = spawnSync(process.execPath, [script, '--calibrate-sqlite', input, '--output', output], {encoding: 'utf8'});
  assert.equal(result.status, 0, result.stderr);
  const fixed = await readFixedSQLiteComparison(output, baseline.environment, 'isolated');
  assert.deepEqual(fixed.baseline, baseline);
  assert.match(fixed.profile.qualification, /not an unconditional SDK SLA/u);
  await assert.rejects(readFixedSQLiteComparison(output, {...baseline.environment, node: 'foreign'}, 'isolated'), /environment differs/u);
  await assert.rejects(readFixedSQLiteComparison(output, baseline.environment, 'concurrent'), /load differs/u);
  fixed.profile.entries[0].p95Ms = 1000;
  await writeFile(output, JSON.stringify(fixed));
  await assert.rejects(readFixedSQLiteComparison(output, baseline.environment, 'isolated'), /fixed policy/u);
});

test('aggregation retains the exact pre-measurement comparison and refuses a missing or changed collector copy', async t => {
  const baseline = syntheticSQLiteBaseline(), comparison = {baseline, profile: calibrateSqliteComparisonProfile(baseline)};
  const p = await reports(t, comparison);
  await p.add('warm', ['warm-select']);
  const result = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(result.comparison, comparison);
  type CollectorReport = Awaited<ReturnType<Awaited<ReturnType<typeof reports>>['add']>>['report'];
  for (const mutate of [r => {delete r.comparison;}, r => {r.comparison!.profile.entries[0].p95Ms += 1;}] satisfies ((report: CollectorReport) => void)[]) {
    const invalid = await reports(t, comparison), original = await invalid.add('warm', ['warm-select']);
    mutate(original.report); await original.save();
    await assert.rejects(combineOrdinaryPerformanceMeasurements(invalid.root), /comparison differs/u);
    await assert.rejects(readFile(join(invalid.root, 'measurements.json')), {code: 'ENOENT'});
  }
});

test('Result storage raw control survives calibration, binding and aggregation without claiming public coverage', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-result-storage-policy-test-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const baseline = syntheticSQLiteBaseline(), resultControl = syntheticResultStorageControl(baseline);
  const input = join(root, 'baseline.json'), control = join(root, 'result.json'), output = join(root, 'comparison.json');
  await writeFile(input, JSON.stringify(baseline)); await writeFile(control, JSON.stringify(resultControl));
  const script = fileURLToPath(new URL('./operation-performance.mjs', import.meta.url));
  const run = spawnSync(process.execPath, [script, '--calibrate-sqlite', input,
    '--result-control', control, '--output', output], {encoding: 'utf8'});
  assert.equal(run.status, 0, run.stderr);
  const fixed = await readFixedSQLiteComparison(output, baseline.environment, baseline.load);
  assert.deepEqual(fixed.resultControl, resultControl);
  assert.match(fixed.profile.resultStorage!.qualification, /not an unconditional SDK SLA/u);
  const p = await reports(t, fixed); await p.add('warm', ['warm-result']);
  const combined = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(combined.comparison, fixed);
  fixed.resultControl.cleanup.closed = false; await writeFile(output, JSON.stringify(fixed));
  await assert.rejects(readFixedSQLiteComparison(output, baseline.environment, baseline.load), /successful unprofiled/u);
});

test('same-cohort warm and process reports retain their exact raw samples without inventing missing gates', async t => {
  const p = await reports(t);
  await p.add('warm', ['warm-select', 'warm-result', 'warm-status',
    'warm-join', 'warm-union', 'warm-decimal-sum']);
  await p.add('cold-existing', ['cold-existing']); await p.add('first-init', ['first-init']);
  const result = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(result.latency.map((row: {operation: string}) => row.operation),
    ['warm-select', 'warm-result', 'warm-status', 'warm-join', 'warm-union', 'warm-decimal-sum',
      'cold-existing', 'first-init']);
  assert.equal(result.collectors.length, 3);
  assert.equal(Object.hasOwn(result, 'structure'), false);
  assert.equal(Object.hasOwn(result, 'history'), false);
  assert(result.latency.every((row: {samples: readonly unknown[]}) => row.samples.length === 1));
});

test('missing collector families stay incomplete instead of manufacturing successful observations', async t => {
  const p = await reports(t);
  const output = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(output.latency, []); assert.deepEqual(output.functional.rows, []);
  assert.equal(assessPerformanceEvidence(output).status, 'incomplete');
});

test('small-query reports retain the exact protocol query, oracle and raw identity without completing release evidence', async t => {
  const p = await reports(t);
  const original = await p.add('warm', ['warm-join', 'warm-union', 'warm-decimal-sum']);
  for (const series of original.report.latency) {
    Object.assign(series, {profiled: false, load: 'isolated'});
    Object.assign(series.samples[0], {cohortSha256: series.cohortSha256,
      cpuUserUs: 1, cpuSystemUs: 1, pid: 1, cpuScope: 'synthetic fixture',
      hostId: 'synthetic-host', stateId: 'synthetic-state', completed: true, verified: true});
  }
  original.report.functional.rows = original.report.latency.map(({operation, query}) => ({operation,
    completed: true, expectedSha256: hash(JSON.stringify(query!.expected)),
    actualSha256: hash(JSON.stringify(query!.expected))}));
  await original.save();
  const output = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
  assert.deepEqual(output.latency, original.report.latency);
  assert.deepEqual(output.functional.rows, original.report.functional.rows);
  assert.deepEqual(output.latency.map((series: {query: {expected: unknown}}) => series.query.expected),
    [[{id: 1, label: 'joined'}], [{id: 1}, {id: 2}], [{total: '4.00'}]]);
  assert.equal(assessPerformanceEvidence(output).status, 'incomplete');
  for (const mutation of ['query', 'oracle', 'series-identity', 'sample-identity']) {
    const invalid = await reports(t), report = await invalid.add('warm', ['warm-decimal-sum']);
    const series = report.report.latency[0];
    if (mutation === 'query') series.query!.text = 'SELECT 1 AS total';
    if (mutation === 'oracle') (series.query! as {expected: unknown}).expected = [{total: 4}];
    if (mutation === 'series-identity') series.fixtureSha256 = 'b'.repeat(64);
    if (mutation === 'sample-identity') delete series.samples[0].fixtureSha256;
    await report.save();
    await assert.rejects(combineOrdinaryPerformanceMeasurements(invalid.root), /query identity|query differs/u);
    await assert.rejects(readFile(join(invalid.root, 'measurements.json')), {code: 'ENOENT'});
  }
});

test('functional small-query hashes are bound to the independent protocol oracle', async t => {
  for (const mutation of ['both-hashes', 'actual-hash', 'missing-functional-row']) {
    const p = await reports(t), original = await p.add('warm', ['warm-decimal-sum']);
    const expectedSha256 = hash(JSON.stringify([{total: '4.00'}]));
    original.report.functional.rows.push({operation: 'warm-decimal-sum', completed: true,
      expectedSha256, actualSha256: expectedSha256});
    if (mutation === 'both-hashes') Object.assign(original.report.functional.rows[0],
      {expectedSha256: 'b'.repeat(64), actualSha256: 'b'.repeat(64)});
    if (mutation === 'actual-hash') original.report.functional.rows[0].actualSha256 = 'b'.repeat(64);
    if (mutation === 'missing-functional-row') original.report.functional.rows = [];
    await original.save();
    if (mutation === 'missing-functional-row') {
      const output = JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(p.root)) as unknown as string);
      assert.deepEqual(output.functional.rows, []);
      // Absent functional coverage remains absent for the release assessor.
    } else {
      await assert.rejects(combineOrdinaryPerformanceMeasurements(p.root), /Functional query oracle|functional query result/u);
      await assert.rejects(readFile(join(p.root, 'measurements.json')), {code: 'ENOENT'});
    }
  }
});

test('foreign identities and missing or changed raw measurements refuse aggregation', async t => {
  for (const mutation of ['source', 'cohort', 'environment', 'protocol', 'operation', 'missing-raw', 'changed-raw']) {
    const p = await reports(t), original = await p.add('warm', ['warm-select']);
    if (mutation === 'source') original.report.sourceSha = 'b'.repeat(40);
    if (mutation === 'cohort') original.report.cohortSha256 = 'b'.repeat(64);
    if (mutation === 'environment') original.report.environmentSha256 = 'b'.repeat(64);
    if (mutation === 'protocol') original.report.historyProtocolSha256 = 'b'.repeat(64);
    if (mutation === 'operation') original.report.latency[0].operation = 'first-init';
    await original.save();
    if (mutation === 'missing-raw') await rm(join(original.directory, 'samples.jsonl'));
    if (mutation === 'changed-raw') await writeFile(join(original.directory, 'samples.jsonl'), '{}\n');
    await assert.rejects(combineOrdinaryPerformanceMeasurements(p.root), mutation);
    if (mutation === 'missing-raw') {
      const script = fileURLToPath(new URL('./ordinary-operation-packages.mjs', import.meta.url));
      const result = spawnSync(process.execPath, [script, 'combine', p.root], {encoding: 'utf8'});
      assert.equal(result.status, 1); assert.match(result.stderr, /ENOENT/u);
    }
  }
});

test('successful samples cannot hide failed or unfinished original cleanup and package verification', async t => {
  const valid = await reports(t);
  await valid.add('warm', ['warm-select']);
  assert.equal(JSON.parse(await readFile(await combineOrdinaryPerformanceMeasurements(valid.root)) as unknown as string).latency.length, 1);
  type CollectorReport = Awaited<ReturnType<Awaited<ReturnType<typeof reports>>['add']>>['report'];
  for (const [family, mutate] of [
    ['warm', r => {r.cleanup.closed = false;}],
    ['warm', r => {delete r.cleanup.closed;}],
    ['warm', r => {r.cleanup.failure = {message: 'close failed'};}],
    ['warm', r => {r.firstFailure = {message: 'original operation failed'};}],
    ['warm', r => {r.packageFailure = 'changed installed payload';}],
    ['warm', r => {r.installedPayloadsUnchanged = false;}],
    ['warm', r => {delete r.installedPayloadsUnchanged;}],
    ['cold-existing', r => {r.cleanup.allChildrenExited = false;}],
    ['first-init', r => {delete r.cleanup.allOriginalClientsClosed;}],
  ] satisfies [string, (report: CollectorReport) => void][]) {
    const p = await reports(t), original = await p.add(family, [family === 'warm' ? 'warm-select' : family]);
    original.report.latency[0].samples[0].completed = true;
    original.report.latency[0].samples[0].verified = true;
    original.report.functional.rows.push({operation: original.report.latency[0].operation, completed: true,
      expectedSha256: 'c'.repeat(64), actualSha256: 'c'.repeat(64)});
    mutate(original.report); await original.save();
    const reportBefore = await readFile(join(original.directory, 'measurements.json'));
    const rawBefore = await readFile(join(original.directory, 'samples.jsonl'));
    await assert.rejects(combineOrdinaryPerformanceMeasurements(p.root), /Collector|Original/u);
    await assert.rejects(readFile(join(p.root, 'measurements.json')), {code: 'ENOENT'});
    assert.deepEqual(await readFile(join(original.directory, 'measurements.json')), reportBefore);
    assert.deepEqual(await readFile(join(original.directory, 'samples.jsonl')), rawBefore);
  }
});

test('record-only prepares the same five original packages with its own bound protocol', async t => {
  const p = await packages(t);
  const result = await prepareOrdinaryPerformanceConsumer({...p, install: syntheticInstall, mode: 'record-only'});
  const controls = JSON.parse(await readFile(result.controlsPath) as unknown as string);
  assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodeOperationProtocol('record-only'))));
  assert.equal(controls.comparison, undefined);
});

test('record-only trend lane reuses exact normal packages without dispatch, rebuild, or speed gating', () => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
  const job = workflow.jobs['main-performance'];
  assert.match(job.if!, /github.event_name == 'schedule'/u);
  assert.match(job.if!, /github.ref == 'refs\/heads\/main'/u);
  assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
  assert.equal(job['timeout-minutes'], 15);
  const download = job.steps.find(step => step.uses === './.github/actions/download-client-packages');
  assert.equal(download!.with!['artifact-id'], '${{ needs.client-packages.outputs.artifact-id }}');
  const preparations = job.steps.filter(step => step.run === 'npm ci');
  assert.equal(preparations.length, 1);
  const [prepare] = preparations;
  assert(job.steps.indexOf(prepare) < job.steps.findIndex(step => step.run?.includes('ordinary-operation-packages.mjs prepare')));
  assert.equal(prepare.if, undefined);
  assert.equal(prepare['continue-on-error'], undefined);
  const commands = job.steps.filter(step => step !== prepare).map(step => step.run ?? '').join('\n');
  assert.match(commands, /ordinary-operation-packages.mjs prepare/u);
  assert.match(commands, /benchmark-node-operations.mjs/u);
  assert.match(commands, /benchmark-node-process-operations.mjs/u);
  assert.match(commands, /--mode record-only/u);
  assert.doesNotMatch(commands, /npm (?:ci|run|pack)|continue-on-error|workflow_dispatch/u);
  for (const step of job.steps.filter(step => step.run)) {
    assert.equal(spawnSync('bash', ['-n'], {input: step.run, encoding: 'utf8'}).status, 0);
  }
  const upload = job.steps.find(step => step.uses?.startsWith('actions/upload-artifact@'));
  assert.equal(upload!.if, 'always()'); assert.equal(upload!.with!['if-no-files-found'], 'error');
});
