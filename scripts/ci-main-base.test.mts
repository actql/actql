import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtempSync, mkdirSync, writeFileSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
import {actionsReader, fullCheckpointJobs, policyPaths, resolveMainBaseline} from './ci-main-base.mjs';
import {gateJobs} from './ci-targets.mjs';
import {nativeCoreCiPartitions} from './ci-core-partitions.mjs';
import {parse} from 'yaml';
const sha = (char: string) => char.repeat(40);
const head = sha('d'), previous = sha('c'), base = sha('b');
const requiredJobs = fullCheckpointJobs(['select-targets', 'preflight', 'lint', 'spec', 'core', 'native-macos', 'client', 'pipeline-evidence']);
type CheckpointJob = {
  name: string;
  run_id: number;
  run_attempt: number;
  head_sha: string;
  status: string;
  conclusion: string | null;
};
type CheckpointJobs = {total_count: number; jobs: CheckpointJob[]};

function fixture() {
  const run = {id: 101, run_attempt: 1, workflow_id: 7, path: '.github/workflows/ci.yml', event: 'push', head_branch: 'main',
    repository: {id: 12, full_name: 'actql/actql'}, head_repository: {id: 12}, head_sha: base, status: 'completed', conclusion: 'success'};
  const jobs = {total_count: requiredJobs.length, jobs: requiredJobs.map(name => ({name, run_id: 101, run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'}))};
  const calls: string[] = [];
  const state: {
    run: typeof run;
    jobs: CheckpointJobs;
    runs: typeof run[];
    current: typeof run;
    policyChanged: boolean | string;
  } = {run, jobs, runs: [run], current: run, policyChanged: false};
  const git = (args: readonly string[]) => {
    if (args[0] === 'replace') return '';
    if (args[0] === 'rev-list') return `${head}\n${previous}\n${base}\n`;
    if (args[1] === 'HEAD') return head;
    if (args[1] === '--is-shallow-repository') return 'false';
    if (args[1] === '--git-path') return '/tmp/actql-ci-no-grafts-fixture';
    const changedPolicy = state.policyChanged === true ||
      typeof state.policyChanged === 'string' && args[1].endsWith(':' + state.policyChanged);
    return changedPolicy && args[1].startsWith(base) ? sha('f') : sha('a');
  };
  const request = async (path: string) => {
    calls.push(path);
    if (path === '/actions/workflows/ci.yml') return {id: 7, path: '.github/workflows/ci.yml', state: 'active'};
    if (path.includes('/runs?')) return {workflow_runs: state.runs};
    if (path.includes('/jobs?')) return state.jobs;
    return state.current;
  };
  return {state, calls, options: {testedSha: head, repository: 'actql/actql', repositoryId: 12, requiredJobs, git, request}};
}
test('full checkpoint binds tested SHA, ancestry, policy and exact successful attempt', async () => {
  const {options, calls} = fixture();
  const result = await resolveMainBaseline(options);
  assert.equal(result.baseSha, base); assert.equal(result.testedSha, head);
  assert.equal(result.runId, 101); assert.equal(result.runAttempt, 1);
  assert.deepEqual(result.policy.map(p => p.path), policyPaths);
  assert(calls.includes('/actions/runs/101/attempts/1/jobs?per_page=100'));
});
// Independent full-workflow inventory: focused-tests runs only in its own
// narrow profile and is skipped alongside the successful full families.
const clientMatrices = {
  'client-readme-packed': ['22.22.0', '24'],
  'client-direct-model': ['22.22.0', '24.21.0'],
};
const matrixJobs = (family: string, versions: readonly string[]) => versions.map(node => `${family} (${node})`);
const fullWorkflowJobs = ['check', 'select-targets', 'preflight', 'lint',
  'core (js)', 'core (wasm)', 'core (native 1/2)', 'core (native 2/2)', 'core (native scoped-runtime)', 'core (native scoped-review)', 'host', 'client', 'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-mock', 'native-cli-linux-local-installed', 'native',
  'spec', 'session-evidence', 'session-controls', 'pipeline-evidence', 'pipeline-validation', 'native-macos', 'python-wheels',
  'native-separated-network (direct)', 'native-separated-network (store)', 'workers', 'connector-addition', 'duckdb-node',
  ...Object.entries(clientMatrices).flatMap(([family, versions]) => matrixJobs(family, versions))];
function fullWorkflowFixture() {
  const f = fixture();
  f.options.requiredJobs = fullCheckpointJobs(gateJobs);
  f.state.jobs.jobs = [...fullWorkflowJobs.map(name => ({name, run_id: 101,
    run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'})),
  {name: 'focused-tests', run_id: 101, run_attempt: 1, head_sha: base,
    status: 'completed', conclusion: 'skipped'}];
  f.state.jobs.total_count = f.state.jobs.jobs.length;
  return f;
}
test('real gate inventory accepts complete full main with skipped focused-only job', async () => {
  const {options} = fullWorkflowFixture();
  assert.equal((await resolveMainBaseline(options)).baseSha, base);
  assert.deepEqual([...options.requiredJobs].sort(), [...fullWorkflowJobs].sort());
});
test('full checkpoint Client identities match the exact supported Node workflow matrix jobs', () => {
  const workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
  for (const [family, versions] of Object.entries(clientMatrices)) {
    const job = workflow.jobs[family];
    assert.equal(job.name, family + ' (${{ matrix.node }})');
    assert.deepEqual(job.strategy.matrix.node, versions);
    assert.deepEqual(job.strategy.matrix.node.map((node: string) => job.name.replace('${{ matrix.node }}', node)),
      fullWorkflowJobs.filter(name => name.startsWith(family + ' (')));
  }
});
test('full checkpoint refuses missing failed skipped or cancelled Client matrix evidence', async () => {
  for (const event of ['push', 'workflow_dispatch']) {
    const complete = fullWorkflowFixture(); complete.state.run.event = event;
    assert.equal((await resolveMainBaseline(complete.options)).baseSha, base, `${event}: complete`);
    for (const [family, versions] of Object.entries(clientMatrices)) {
      for (const name of matrixJobs(family, versions)) {
        for (const outcome of ['missing', 'failure', 'skipped', 'cancelled']) {
          const f = fullWorkflowFixture(); f.state.run.event = event;
          if (outcome === 'missing') f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name !== name);
          else f.state.jobs.jobs.find(job => job.name === name)!.conclusion = outcome;
          // An abstract family row cannot replace a matrix child.
          f.state.jobs.jobs.push({name: family, run_id: 101,
            run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'});
          f.state.jobs.total_count = f.state.jobs.jobs.length;
          assert.equal((await resolveMainBaseline(f.options)).baseSha, null, `${event}: ${name}: ${outcome}`);
        }
      }
    }
  }
});
test('full checkpoint requires all original Native partitions and physical profiles and refuses missing failed cancelled or skipped coverage', async () => {
  for (const name of nativeCoreCiPartitions.map(partition => `core (native ${partition})`)) {
    for (const outcome of ['missing', 'failure', 'cancelled', 'skipped']) {
      const f = fullWorkflowFixture();
      if (outcome === 'missing') f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name !== name);
      else f.state.jobs.jobs.find(job => job.name === name)!.conclusion = outcome;
      if (name === 'core (native 1/2)') f.state.jobs.jobs.push({name: 'core (native source)', run_id: 101,
        run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'});
      if (name.startsWith('core (native scoped-')) f.state.jobs.jobs.push({name: 'core (native scoped)', run_id: 101,
        run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'});
      f.state.jobs.total_count = f.state.jobs.jobs.length;
      assert.equal((await resolveMainBaseline(f.options)).baseSha, null, `${name}: ${outcome}`);
    }
  }
});
test('full checkpoint requires both separated profiles and rejects the old single-job substitute', async () => {
  for (const name of ['native-separated-network (direct)', 'native-separated-network (store)']) {
    for (const outcome of ['missing', 'failure', 'cancelled', 'skipped']) {
      const f = fullWorkflowFixture();
      if (outcome === 'missing') f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name !== name);
      else f.state.jobs.jobs.find(job => job.name === name)!.conclusion = outcome;
      // A historical single-row result cannot supply either missing profile.
      f.state.jobs.jobs.push({name: 'native-separated-network', run_id: 101,
        run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'success'});
      f.state.jobs.total_count = f.state.jobs.jobs.length;
      assert.equal((await resolveMainBaseline(f.options)).baseSha, null, `${name}: ${outcome}`);
    }
  }
});
test('full checkpoint requires both Local producer and independent Mock consumer evidence', async () => {
  for (const name of ['native-cli-linux-local', 'native-cli-linux-local-mock', 'native-cli-linux-local-installed']) {
    for (const outcome of ['missing', 'skipped', 'failure', 'cancelled']) {
      const f = fullWorkflowFixture();
      if (outcome === 'missing') f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name !== name);
      else f.state.jobs.jobs.find(job => job.name === name)!.conclusion = outcome;
      f.state.jobs.total_count = f.state.jobs.jobs.length;
      assert.equal((await resolveMainBaseline(f.options)).baseSha, null, `${name}: ${outcome}`);
    }
  }
});
for (const conclusion of ['missing', 'skipped', 'failure']) {
  test(`full main checkpoint rejects ${conclusion} native-cli-installed evidence`, async () => {
    for (const event of ['push', 'workflow_dispatch']) {
      const {options, state} = fullWorkflowFixture();
      state.run.event = event;
      if (conclusion === 'missing') {
        state.jobs.jobs = state.jobs.jobs.filter(job => job.name !== 'native-cli-installed');
      } else {
        state.jobs.jobs.find(job => job.name === 'native-cli-installed')!.conclusion = conclusion;
      }
      state.jobs.total_count = state.jobs.jobs.length;
      assert.equal((await resolveMainBaseline(options)).baseSha, null, event);
    }
  });
}
test('manual proof checkpoint needs no push-only monitor and schedule cannot supply reuse', async () => {
  const f = fullWorkflowFixture();
  f.state.run.event = 'workflow_dispatch';
  for (const name of ['main-performance', 'health-quick']) f.state.jobs.jobs.push({name,
    run_id: 101, run_attempt: 1, head_sha: base, status: 'completed', conclusion: 'skipped'});
  f.state.jobs.total_count = f.state.jobs.jobs.length;
  assert.equal((await resolveMainBaseline(f.options)).baseSha, base);
  f.state.run.event = 'schedule';
  assert.equal((await resolveMainBaseline(f.options)).baseSha, null);
});
test('manual main checkpoint accepts the approved optional macOS skip and retains all primary targets', async () => {
  const {options, state, calls} = fullWorkflowFixture();
  state.run.event = 'workflow_dispatch';
  state.jobs.jobs.find(job => job.name === 'native-macos')!.conclusion = 'skipped';
  assert.equal((await resolveMainBaseline(options)).baseSha, base);
  assert(calls.some(path => path.includes('/runs?branch=main&status=success&')));
  for (const name of fullWorkflowJobs.filter(name => name !== 'native-macos')) {
    const f = fullWorkflowFixture(); f.state.run.event = 'workflow_dispatch';
    f.state.jobs.jobs.find(job => job.name === name)!.conclusion = 'skipped';
    assert.equal((await resolveMainBaseline(f.options)).baseSha, null, name);
  }
});
test('manual branch, probe-only inventory and missing optional job cannot become a main checkpoint', async () => {
  for (const change of [
    f => f.state.run.head_branch = 'feature',
    f => { f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name === 'check'); },
    f => { f.state.jobs.jobs = f.state.jobs.jobs.filter(job => job.name !== 'native-macos'); },
    f => { f.state.jobs.jobs.find(job => job.name === 'native-macos')!.conclusion = 'failure'; },
  ] satisfies ((f: ReturnType<typeof fixture>) => void)[]) {
    const f = fullWorkflowFixture(); f.state.run.event = 'workflow_dispatch'; change(f);
    f.state.jobs.total_count = f.state.jobs.jobs.length;
    assert.equal((await resolveMainBaseline(f.options)).baseSha, null);
  }
});
test('checkpoint reread cannot change the original trigger from dispatch to push', async () => {
  const f = fullWorkflowFixture(); f.state.run.event = 'workflow_dispatch';
  f.state.current = {...f.state.run, event: 'push'};
  assert.equal((await resolveMainBaseline(f.options)).baseSha, null);
});
test('every full-workflow family remains required despite the focused-only skip', async () => {
  for (const name of fullWorkflowJobs) {
    const {options, state} = fullWorkflowFixture();
    state.jobs.jobs.find(job => job.name === name)!.conclusion = 'skipped';
    assert.equal((await resolveMainBaseline(options)).baseSha, null, name);
  }
});
test('successful focused profile cannot replace required full target evidence', async () => {
  const {options, state} = fullWorkflowFixture();
  state.jobs.jobs.find(job => job.name === 'focused-tests')!.conclusion = 'success';
  state.jobs.jobs.find(job => job.name === 'core (wasm)')!.conclusion = 'skipped';
  assert.equal((await resolveMainBaseline(options)).baseSha, null);
});
for (const [key, value] of Object.entries({event: 'pull_request', head_branch: 'side', path: '.github/workflows/other.yml', workflow_id: 9,
  head_sha: sha('e'), conclusion: 'cancelled', status: 'in_progress', repository: {id: 99, full_name: 'actql/actql'}, head_repository: {id: 99}})) {
  test(`rejects wrong run ${key} regardless of display name`, async () => {
    const {options, state} = fixture();
    (state.run as Record<string, unknown>)[key] = value; (state.run as typeof state.run & {name: string}).name = 'CI';
    assert.equal((await resolveMainBaseline(options)).baseSha, null);
  });
}
for (const conclusion of ['skipped', 'failure', 'cancelled', null]) {
  test(`narrow or incomplete ${conclusion} job cannot reset checkpoint`, async () => {
    const {options, state} = fixture(); state.jobs.jobs.find(j => j.name === 'core (wasm)')!.conclusion = conclusion;
    assert.equal((await resolveMainBaseline(options)).baseSha, null);
  });
}
test('missing, duplicate, truncated, wrong SHA and cross-attempt jobs are rejected', async () => {
  for (const change of [s => s.jobs.jobs.pop(), s => s.jobs.jobs.push(s.jobs.jobs[0]), s => s.jobs.total_count++,
    s => s.jobs.jobs[0].head_sha = head, s => s.jobs.jobs[0].run_attempt = 2, s => s.jobs.jobs[0].run_id = 102] satisfies ((s: ReturnType<typeof fixture>['state']) => void)[]) {
    const {options, state} = fixture(); change(state);
    assert.equal((await resolveMainBaseline(options)).baseSha, null);
  }
});
test('rerun during inspection, workflow policy drift and shallow history fall back full', async () => {
  const a = fixture(); a.state.current = {...a.state.run, run_attempt: 2};
  assert.equal((await resolveMainBaseline(a.options)).baseSha, null);
  const b = fixture(); b.state.policyChanged = true;
  assert.equal((await resolveMainBaseline(b.options)).baseSha, null);
  const c = fixture(); const original = c.options.git;
  c.options.git = args => args[1] === '--is-shallow-repository' ? 'true' : original(args);
  assert.equal((await resolveMainBaseline(c.options)).baseSha, null);
});
test('API failure and bounded history never silently use push.before', async () => {
  const f = fixture(); f.options.request = async () => {throw new Error('secret-token-must-not-leak');};
  const result = await resolveMainBaseline(f.options);
  assert.equal(result.baseSha, null); assert(!result.reason.includes('secret-token'));
  const g = fixture(); g.state.runs = []; assert.equal((await resolveMainBaseline(g.options)).baseSha, null);
});
test('private Actions requests use existing token only at fixed GitHub API origin', async () => {
  let captured: {url: RequestInfo | URL; options?: RequestInit} | undefined;
  const request = actionsReader({repository: 'actql/actql', token: 'fixture-only', fetchImpl: async (url, options) => {
    captured = {url, options}; return {ok: true, json: async () => ({ok: true})} as Response;
  }});
  assert.deepEqual(await request('/actions/workflows/ci.yml'), {ok: true});
  assert.equal(captured!.url, 'https://api.github.com/repos/actql/actql/actions/workflows/ci.yml');
  assert.equal((captured!.options!.headers as Record<string, string>).authorization, 'Bearer fixture-only');
  assert.equal(captured!.options!.redirect, 'error');
  await assert.rejects(request('https://other.example/actions/a'));
  assert.throws(() => actionsReader({repository: 'actql/actql', token: ''}));
});
test('A product change without successful CI followed by declaration B keeps product in cumulative diff', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'actql-ci-carryforward-'));
  const git = (args: readonly string[]) => execFileSync('git', args, {cwd: dir, encoding: 'utf8'});
  try {
    git(['init', '-q']); git(['config', 'user.name', 'Fixture']); git(['config', 'user.email', 'fixture@example.invalid']);
    mkdirSync(join(dir, '.github'), {recursive: true}); mkdirSync(join(dir, 'scripts')); mkdirSync(join(dir, 'src'));
    writeFileSync(join(dir, '.github/policy'), 'policy');
    for (const path of policyPaths.slice(1)) writeFileSync(join(dir, path), 'policy');
    writeFileSync(join(dir, 'src/product.mbt'), 'original'); git(['add', '.']); git(['commit', '-qm', 'C verified']); const c = git(['rev-parse', 'HEAD']).trim();
    writeFileSync(join(dir, 'src/product.mbt'), 'changed'); git(['add', '.']); git(['commit', '-qm', 'A unverified']); const a = git(['rev-parse', 'HEAD']).trim();
    mkdirSync(join(dir, 'proofs/relation-pipeline/fixtures'), {recursive: true});
    writeFileSync(join(dir, 'proofs/relation-pipeline/fixtures/new-case.json'), '{}');
    git(['add', '.']); git(['commit', '-qm', 'B declaration']); const b = git(['rev-parse', 'HEAD']).trim();
    const f = fixture(); f.state.run.head_sha = c; for (const job of f.state.jobs.jobs) job.head_sha = c;
    // A cancelled run is not supplied by the successful-runs API. Even if supplied, it is rejected.
    f.state.runs.unshift({...f.state.run, id: 102, head_sha: a, conclusion: 'cancelled'});
    const result = await resolveMainBaseline({...f.options, testedSha: b, git});
    assert.equal(result.baseSha, c); assert.notEqual(result.baseSha, a);
    const paths = git(['diff', '--name-only', result.baseSha, b]).trim().split('\n');
    assert(paths.includes('src/product.mbt')); assert.equal(paths.length, 2);
  } finally {rmSync(dir, {recursive: true, force: true});}
});

test('main admission policy changes invalidate otherwise successful checkpoint reuse', async () => {
  assert(policyPaths.includes('scripts/ci-preflight.mts'));
  const f = fixture(), originalGit = f.options.git;
  f.options.git = args => args[1] === `${base}:scripts/ci-preflight.mts` ? sha('f') : originalGit(args);
  assert.equal((await resolveMainBaseline(f.options)).baseSha, null);
});


test('main checkpoints bind authored TypeScript rather than ignored runtime outputs', async () => {
  for (const member of ['scripts/ci-targets.mts', 'scripts/test-execution.mts', 'scripts/packed-query-evidence.mts',
    'scripts/test-execution-reporter.mts', 'scripts/ci-core-partitions.mts', 'tsconfig.base.json',
    'tsconfig.tooling.json', 'scripts/typescript-executable-modes.mts', 'package-lock.json']) {
    assert(policyPaths.includes(member));
    const changed = fixture(); changed.state.policyChanged = member;
    assert.equal((await resolveMainBaseline(changed.options)).baseSha, null, member);
  }
  assert(!policyPaths.includes('scripts/ci-targets.mjs'));
  assert(!policyPaths.includes('scripts/test-execution.mjs'));
});

test('a checkpoint with only the earlier JavaScript selector cannot supply current policy', async () => {
  const f = fixture(), git = f.options.git;
  const reads: (string | undefined)[] = [];
  f.options.git = args => {
    reads.push(args[1]);
    if (args[1] === `${base}:scripts/ci-targets.mts`) throw new Error('No tracked TypeScript selector in earlier commit');
    return git(args);
  };
  assert.equal((await resolveMainBaseline(f.options)).baseSha, null);
  assert(reads.includes(`${base}:scripts/ci-targets.mts`));
  assert(!reads.some(spec => spec?.endsWith(':scripts/ci-targets.mjs')));
});
