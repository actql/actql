// Actual Git/ZIP/Lean/final-consumer composition. API/environment/image facts
// are explicit controlled fixtures, never live Actions or physical authority.
import assert from 'node:assert/strict';
import test from 'node:test';
import {execFileSync} from 'node:child_process';
import {mkdtemp, mkdir, writeFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {archiveFixture, jsonBytes} from './final-archive-fixture.mjs';
import {storedArchive, deflatedArchive} from './archive-fixture.mjs';
import {hash, gitTree, gitInputScope} from './inputs.mjs';
import {isolatedContract, isolatedExperimentPaths, isolatedExperimentDigest} from './isolated-contract.mjs';
import {comparisonPlan} from './plan.mjs';
import {verifyCurrentFamily} from './final.mjs';
import {sealAcceptance, readReadyOrigin, acceptanceName} from './acceptance.mjs';
import {fullCheckpointJobs} from '../../scripts/ci-main-base.mjs';
import {gateJobs} from '../../scripts/ci-targets.mjs';

type Fixture = Awaited<ReturnType<typeof archiveFixture>>;
type ComparisonInput = Parameters<NonNullable<NonNullable<Parameters<typeof archiveFixture>[1]>['comparisonFor']>>[0];
type Request = Fixture['options']['request'];

const root = fileURLToPath(new URL('../../', import.meta.url));
test('real nested original/acceptance ZIPs satisfy the mixed final consumer and remain mandatory once reused', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-reused-archive-'));
  const historical = join(directory, 'fresh-main');
  t.after(() => rm(directory, {recursive: true, force: true}));
  // This Git snapshot retains the reviewed package closure after the Native
  // SQLite capacity review. The current checkout can contain unreviewed
  // package changes and is used only to run the current verifier.
  const source = '48bfe98346f300b974e69977eec776b9b5288d06';
  // All three private Git revisions retain the same scientific inputs.
  // Only a fixture marker outside the action inputs distinguishes them.
  execFileSync('git', ['clone', '--shared', '--no-checkout', '--quiet', root, historical]);
  const git = (args: readonly string[]) => execFileSync('git', args, {cwd: historical, encoding: 'utf8'}).trim();
  git(['checkout', '--quiet', '--detach', source]);
  const revision = async (phase: string) => {
    await writeFile(join(historical, 'fixture-revision.json'), jsonBytes({authority: 'controlled-Git-fixture', phase}));
    git(['add', 'fixture-revision.json']);
    git(['-c', 'user.name=Controlled fixture', '-c', 'user.email=fixture@example.invalid',
      'commit', '--quiet', '-m', `test: record controlled ${phase} fixture`]);
    return git(['rev-parse', 'HEAD']);
  };
  // This positive fixture needs the exact reviewed finite experiment. Current
  // product integrations may change that experiment and correctly leave reuse
  // open. Restore only its independently pinned bytes in this private fixture
  // repository; never rewrite the user's checkout, original receipt or policy.
  const currentExperiment = gitTree(historical, source);
  const authoredSuccessors = isolatedExperimentPaths.filter(path => path.endsWith('.mjs'))
    .map(path => path.slice(0, -4) + '.mts').filter(path => currentExperiment.entries.has(path));
  git(['restore', `--source=${isolatedContract.reviewRevision}`, '--staged', '--worktree', '--',
    ...isolatedExperimentPaths, ...authoredSuccessors]);
  const first = await revision('first-fresh'), second = await revision('second-fresh');
  const current = await revision('mixed-candidate');
  git(['checkout', '--quiet', '--detach', second]);

  assert.equal(isolatedExperimentDigest(gitTree(historical, first)), isolatedContract.experimentDigest);
  assert.equal(isolatedExperimentDigest(gitTree(historical, second)), isolatedContract.experimentDigest);

  const treeAt = gitInputScope(historical);
  const runs = new Map<number,Fixture['run']>(), jobs = new Map<number,Fixture['job'][]>(),
    artifacts = new Map<number,Fixture['artifact']>(), archives = new Map<number,Buffer>();
  const request: Request = async path => {
    if (path === '/actions/workflows/ci.yml') return {id: 2, path: '.github/workflows/ci.yml', state: 'active'};
    if (/^\/actions\/workflows\/2\/runs\?/u.test(path)) return {workflow_runs: [...runs.values()]};
    let match = /^\/actions\/runs\/(\d+)$/u.exec(path);
    if (match) return structuredClone(runs.get(Number(match[1])));
    match = /^\/actions\/runs\/(\d+)\/attempts\/(\d+)\/jobs\?per_page=100$/u.exec(path);
    if (match) {
      const entries = jobs.get(Number(match[1]))!;
      assert(entries.every(job => job.run_attempt === Number(match![2])));
      return {total_count: entries.length, jobs: structuredClone(entries)};
    }
    match = /^\/actions\/runs\/(\d+)\/artifacts\?per_page=100$/u.exec(path);
    if (match) {
      const entries = [...artifacts.values()].filter(value => value.workflow_run.id === Number(match![1]));
      return {total_count: entries.length, artifacts: structuredClone(entries)};
    }
    match = /^\/actions\/artifacts\/(\d+)$/u.exec(path);
    if (match) {assert(artifacts.has(Number(match[1]))); return structuredClone(artifacts.get(Number(match[1])));}
    assert.fail(`Unexpected controlled request: ${path}`);
  };
  const register = (fixture: Fixture, checkId: number) => {
    runs.set(fixture.run.id, fixture.run); artifacts.set(fixture.artifact.id, fixture.artifact);
    archives.set(fixture.artifact.id, fixture.original);
    const complete = fullCheckpointJobs(gateJobs).map((name, index) => ({...fixture.job,
      id: name === 'session-evidence' ? fixture.job.id : name === 'check' ? checkId : 1000 + fixture.run.id * 100 + index,
      name}));
    jobs.set(fixture.run.id, complete);
  };
  const priorFetch = globalThis.fetch;
  // Execute the real bounded two-hop downloader over controlled responses.
  globalThis.fetch = async (url, options) => {
    const value = new URL(url as string);
    if (value.hostname === 'api.github.com') {
      const match = /\/actions\/artifacts\/(\d+)\/zip$/u.exec(value.pathname);
      assert(match && options!.redirect === 'manual'); assert((options!.headers as Record<string,string>).authorization);
      assert(archives.has(Number(match[1])));
      return new Response(null, {status: 302, headers: {location: `https://fixture.blob.core.windows.net/${match[1]}`}});
    }
    assert.equal(value.hostname, 'fixture.blob.core.windows.net');
    assert.equal(options!.redirect, 'error'); assert.equal((options!.headers as Record<string,string> | undefined)?.authorization, undefined);
    return new Response(archives.get(Number(value.pathname.slice(1))) as BodyInit, {status: 200});
  };
  t.after(() => {globalThis.fetch = priorFetch;});
  const compare = (repository: string) => ({context, catalog, runtime, actionRuntimes}: ComparisonInput) => comparisonPlan({root: repository,
    context, runtime, actionRuntimes, directory, treeAt, token: 'controlled-fixture-only', request});

  const a = await archiveFixture(t, {repository: historical, revision: first, closed: true, treeAt, requestFor: request});
  register(a, 7);
  const b = await archiveFixture(t, {repository: historical, revision: second, runId: 13, attempt: 1,
    jobId: 15, artifactId: 16, closed: true, treeAt, requestFor: request, comparisonFor: compare(historical)});
  register(b, 17);
  const accepted = await verifyCurrentFamily({...b.options, treeAt, token: 'controlled-fixture-only'});
  assert.equal(accepted.comparison.confirmation.status, 'confirmed');
  assert(accepted.applications.every(application => application.acquisition === 'fresh'));
  const {acceptanceInputs, ...result} = accepted;
  const acceptance = sealAcceptance({result, observations: acceptanceInputs.observations,
    owner: {runId: 13, runAttempt: 1, jobId: 17}, event: 'workflow_dispatch', branch: 'main',
    sourceArtifact: {id: 16, digest: hash(b.original)}, certificateDigest: hash(b.members.get('checked.json')!)});
  assert.deepEqual(acceptance.ready.map(value => value.actionId), ['mutations-js']);
  const acceptanceBytes = storedArchive([['verified-family.json', jsonBytes(acceptance)]]);
  const acceptanceArchive = join(directory, 'acceptance.zip'); await writeFile(acceptanceArchive, acceptanceBytes);
  artifacts.set(18, {...b.artifact, id: 18, name: acceptanceName(b.options.context),
    digest: `sha256:${hash(acceptanceBytes)}`, size_in_bytes: acceptanceBytes.length});
  archives.set(18, acceptanceBytes);

  git(['checkout', '--quiet', '--detach', current]);
  const candidate = await archiveFixture(t, {repository: historical, runId: 30, attempt: 1, jobId: 35, artifactId: 36,
    event: 'pull_request', branch: 'controlled-feature', closed: true, treeAt, requestFor: request, comparisonFor: compare(historical),
    reusedOriginal: {source: b.original, acceptance: acceptanceBytes, receipt: b.members.get('receipts/mutations-js.json')!},
    readReady: (comparison, context) => readReadyOrigin({root: historical, catalog: b.catalog, sourceArchive: b.options.archive,
      sourceArtifact: {id: 16, digest: hash(b.original)}, baseline: comparison.baseline as Parameters<typeof readReadyOrigin>[0]['baseline'], candidateContext: context,
      treeAt, request, token: 'controlled-fixture-only', directory,
      artifactId: 18, archive: acceptanceArchive, expectedDigest: hash(acceptanceBytes)}),
  });
  register(candidate, 37);
  let index = 0;
  const consume = async (members = candidate.members) => {
    const out = join(directory, `consumer-${index++}`); await mkdir(out);
    // Compress only the outer transport: nested original ZIP/member bytes stay exact.
    const bytes = deflatedArchive(members), archive = join(out, 'candidate.zip'); await writeFile(archive, bytes);
    if (index === 1) t.diagnostic(JSON.stringify({fixture: 'nested-archive-transport',
      members: members.size, decodedMemberBytes: [...members.values()].reduce((sum, value) => sum + value.length, 0),
      storedBytes: candidate.original.length, nestedOriginalBytes: b.original.length, deflatedBytes: bytes.length}));
    Object.assign(candidate.artifact, {digest: `sha256:${hash(bytes)}`, size_in_bytes: bytes.length});
    return verifyCurrentFamily({...candidate.options, directory: out, archive, expectedDigest: hash(bytes), treeAt, token: 'controlled-fixture-only'});
  };
  const checked = await consume();
  assert.equal(checked.lean.accepted, true); assert.equal(checked.requiredActions.length, 30);
  assert.deepEqual(checked.applications.filter(value => value.acquisition === 'reused').map(value => value.actionId), ['mutations-js']);
  assert(checked.applications.filter(value => value.actionId !== 'mutations-js').every(value => value.acquisition === 'fresh'));
  assert.equal(checked.comparison.confirmation.status, 'confirmed');
  assert.deepEqual(checked.costObservation.actions.find(value => value.actionId === 'mutations-js')!.currentMilliseconds, null);
  assert.equal(checked.costObservation.netRunnerSavingsMilliseconds, null);
  assert(candidate.members.get('receipts/mutations-js.json')!.equals(b.members.get('receipts/mutations-js.json')!));
  assert(!candidate.members.has('isolated-execution.json'));

  // Availability becomes mandatory once the candidate omitted the execution.
  const final = jobs.get(13)!.find(value => value.id === 17)!;
  final.conclusion = 'failure';
  await assert.rejects(consume(), /Required full main checkpoint no longer verifies/u); final.conclusion = 'success';
  artifacts.get(18)!.expired = true;
  await assert.rejects(consume(), {name: 'ArtifactUnavailable'}); artifacts.get(18)!.expired = false;
  for (const mutate of [
    members => members.delete('reused/session-origin.zip'),
    members => members.delete('reused/session-applicability.zip'),
  ] satisfies ((members: Map<string,Buffer>) => unknown)[]) {
    const members = new Map(candidate.members); mutate(members);
    await assert.rejects(consume(members), /Missing\/unbounded retained original/u);
  }
  const corrupted = new Map(b.members);
  corrupted.set('receipts/mutations-js.json', Buffer.from('changed original bytes'));
  const replaced = new Map(candidate.members); replaced.set('reused/session-origin.zip', storedArchive(corrupted));
  await assert.rejects(consume(replaced), /SHA-256|digest/u);
  runs.get(13)!.head_branch = 'feature';
  await assert.rejects(consume(), /protected main integration/u); runs.get(13)!.head_branch = 'main';
});
