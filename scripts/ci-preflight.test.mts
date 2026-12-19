import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, renameSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {parseCommands} from './verification-actions.mjs';
import {workflowCommands} from './fixtures/workflow-commands.fixture.mjs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {assertCurrentRevision, readRef, revisionToCheck} from './ci-preflight.mjs';
import {gateJobs, selectTargets, verifyGate} from './ci-targets.mjs';

type WorkflowStep = {name?: string; uses?: string; run?: string; if?: string;
  with: Record<string, string | number | boolean>; 'continue-on-error'?: boolean};
type Workflow = {permissions: unknown; jobs: Record<string, {needs: string[]; if: string; steps: WorkflowStep[];
  'continue-on-error'?: boolean}>};
type EventPayload = NonNullable<Parameters<typeof assertCurrentRevision>[1]>;
type MainFixture = {context: NodeJS.ProcessEnv; body: EventPayload};
type Outcome = NonNullable<Parameters<typeof verifyGate>[1][string]>;

const head = 'a'.repeat(40), merge = 'b'.repeat(40), newer = 'c'.repeat(40);
const env = {GITHUB_SHA: merge, GITHUB_REPOSITORY: 'actql/actql', GITHUB_EVENT_NAME: 'pull_request'};
const payload = {number: 123, pull_request: {head: {sha: head}}};
const {jobs, permissions}: Workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
const commands = (name: string) => jobs[name].steps.filter(step => step.run).map(step => step.run!);

test('PR admission compares current head with event head, not the synthetic tested merge', async () => {
  assert.deepEqual(revisionToCheck(env, payload), {ref: 'pull/123/head', expected: head});
  assert.deepEqual(await assertCurrentRevision(env, payload, async (repo, ref) => {
    assert.equal(repo, 'actql/actql'); assert.equal(ref, 'pull/123/head'); return head;
  }, {checkoutRevision: merge}), {ref: 'pull/123/head', revision: head});
  await assert.rejects(assertCurrentRevision(env, payload, async () => newer, {checkoutRevision: merge}), /superseded/u);
});
test('main-only advance does not invalidate an unchanged PR head', async () => {
  const calls: string[] = [];
  const result = await assertCurrentRevision(env,
    {...payload, pull_request: {...payload.pull_request, base: {sha: newer}}} as EventPayload,
    async (repo, ref) => { calls.push(ref); return head; }, {checkoutRevision: merge});
  assert.equal(result.revision, head);
  assert.deepEqual(calls, ['pull/123/head']);
});
test('working-branch push and dispatch admission retain the latest-ref guard', async () => {
  for (const event of ['push', 'workflow_dispatch']) {
    const context = {...env, GITHUB_EVENT_NAME: event, GITHUB_REF: 'refs/heads/feature'};
    assert.deepEqual(revisionToCheck(context, {}), {ref: 'heads/feature', expected: merge});
    await assertCurrentRevision(context, {}, async () => merge, {checkoutRevision: merge});
    await assert.rejects(assertCurrentRevision(context, {}, async () => newer, {checkoutRevision: merge}), /superseded/u);
  }
});
test('unavailable, malformed or ambiguous latest revision fails closed', async () => {
  for (const current of [null, '', 'abc', [], {}, '0'.repeat(39)]) {
    await assert.rejects(assertCurrentRevision(env, payload, async () => current as string));
  }
  await assert.rejects(assertCurrentRevision(env, payload, async () => { throw Error('offline'); }, {checkoutRevision: merge}), /offline/u);
  for (const invalid of [{}, {number: 0}, {number: 123, pull_request: {head: {sha: 'bad'}}}]) {
    assert.throws(() => revisionToCheck(env, invalid));
  }
});
test('read-only ref lookup verifies exact ref/type and never follows token-bearing redirects', async () => {
  const body = {ref: 'refs/pull/123/head', object: {type: 'commit', sha: head}};
  const fetchImpl: typeof fetch = async (url, options) => {
    assert.equal((url as URL).href, 'https://api.github.com/repos/actql/actql/git/ref/pull/123/head');
    assert.equal(options!.redirect, 'error');
    assert.equal(options!.method, undefined);
    assert(options!.signal instanceof AbortSignal);
    return {ok: true, json: async () => body} as Response;
  };
  assert.equal(await readRef('actql/actql', 'pull/123/head', {token: 'fixture', fetchImpl}), head);
  for (const result of [{ok: false, status: 403}, {ok: true, json: async () => ({...body, ref: 'refs/heads/main'})},
    {ok: true, json: async () => ({...body, object: {type: 'tag', sha: head}})}]) {
    await assert.rejects(readRef('actql/actql', 'pull/123/head',
      {token: 'fixture', fetchImpl: async () => result as unknown as Response}));
  }
});
test('preflight remains mandatory at the final gate without delaying independent jobs', () => {
  const heavy = ['core-js', 'core-common', 'core-darwin', 'host', 'client-packages', 'client-supported-versions', 'client-supported-sdk-versions', 'client-distribution', 'client-distribution-native', 'client-distribution-callers',
    'client-distribution-mutations', 'client-distribution-packed', 'client-packed', 'client-packed-connectors', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce', 'client-readme-packed', 'client-direct-model',
    'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native-workloads', 'native-http', 'proof-checks', 'pipeline-differential', 'proof-mutations', 'native-macos-workloads',
    'native-separated-network', 'workers', 'connector-addition', 'duckdb-node'];
  for (const name of [...heavy, 'lint', 'spec']) {
    if (name === 'core-darwin') {
    } else if (name === 'native-cli-linux-local') {
      const condition = jobs[name].if.slice(3, -3)
        .replaceAll('needs.select-targets', "needs['select-targets']");
      const enabled = ({event = 'pull_request', result = 'success', profile = 'full',
        manual = false, cancelled = false, privateRepo = false} = {}) => runInNewContext(condition, {
        github: {event_name: event, event: {repository: {
          visibility: privateRepo ? 'private' : 'public', private: privateRepo,
        }}},
        needs: {'select-targets': {result, outputs: {profile}}},
        inputs: {native_shared_remote_linux: manual},
        always: () => true, cancelled: () => cancelled, toJSON: JSON.stringify,
      }, {timeout: 100});
      for (const event of ['pull_request', 'push']) {
        assert.equal(enabled({event}), true);
        for (const result of ['failure', 'cancelled', 'skipped'])
          assert.equal(enabled({event, result}), false);
        assert.equal(enabled({event, profile: 'draft'}), false);
        assert.equal(enabled({event, privateRepo: true}), false);
        assert.equal(enabled({event, cancelled: true}), false);
        assert.equal(enabled({event, result: 'skipped', manual: true}), false);
      }
      const dispatch = {event: 'workflow_dispatch', result: 'skipped', manual: true};
      assert.equal(enabled(dispatch), true);
      for (const refusal of [{manual: false}, {result: 'failure'}, {result: 'cancelled'},
        {cancelled: true}, {privateRepo: true}])
        assert.equal(enabled({...dispatch, ...refusal}), false);
    } else if (name === 'host') {
      const condition = jobs[name].if.slice(3, -3)
        .replaceAll('needs.select-targets', "needs['select-targets']");
      const enabled = ({selected = 'success', profile = 'full', native = 'success', stopped = false} = {}) =>
        runInNewContext(condition, {
          github: {event: {repository: {visibility: 'public', private: false}}},
          needs: {'select-targets': {result: selected, outputs: {profile}}, 'native-cli-linux-local': {result: native}},
          inputs: {}, cancelled: () => stopped, toJSON: JSON.stringify,
        }, {timeout: 100});
      assert.equal(enabled(), true);
      assert.equal(enabled({native: 'failure'}), true);
      assert.equal(enabled({selected: 'failure'}), false);
      assert.equal(enabled({profile: 'draft'}), false);
      assert.equal(enabled({stopped: true}), false);
      const staging = jobs[name].steps.filter(step => step.uses === './.github/actions/stage-linux-local-runtime');
      assert.equal(staging.length, 1);
      assert.equal(staging[0].if, "${{ !cancelled() && steps.cold-runtime-preparation.outcome == 'success' }}");
      assert(jobs[name].needs.includes('native-cli-linux-local'));
    } else if (name === 'client-packages') {
      const condition = jobs[name].if.slice(3, -3)
        .replace(/needs\.([a-z-]+)/gu, (_, job) => `needs[${JSON.stringify(job)}]`);
      const enabled = ({event = 'push', ref = 'refs/heads/ci/integration', native = 'success', ready = 'true', packages = 'success',
        selected = 'success', profile = 'full', stopped = false, privateRepo = false} = {}) => runInNewContext(condition, {
        github: {event_name: event, ref, event: {repository: {
          visibility: privateRepo ? 'private' : 'public', private: privateRepo,
        }}},
        needs: {'select-targets': {result: selected, outputs: {profile}},
          'client-distribution-runtime': {result: packages}, 'native-cli-linux-local': {result: native, outputs: {'local-release-ready': ready}}},
        inputs: {}, cancelled: () => stopped, toJSON: JSON.stringify,
      }, {timeout: 100});
      assert.equal(enabled(), true);
      assert.equal(enabled({native: 'failure'}), false);
      assert.equal(enabled({event: 'pull_request'}), true);
      assert.equal(enabled({ref: 'refs/heads/main', native: 'failure'}), false);
      assert.equal(enabled({event: 'pull_request', native: 'failure'}), false);
      for (const refusal of [{packages: 'failure'}, {ready: 'false'}, {ready: ''}, {stopped: true}, {native: 'cancelled'},
        {native: 'skipped'}, {selected: 'failure'}, {profile: 'draft'}, {privateRepo: true}]) {
        assert.equal(enabled(refusal), false);
      }
    } else assert(!/always\(|failure\(|cancelled\(/u.test(jobs[name].if), `${name} must retain implicit success()`);
  }
  for (const [name, job] of Object.entries(jobs)) {
    if (name === 'check') assert.equal(job.needs.filter(value => value === 'preflight').length, 1);
    else assert(!job.needs?.includes('preflight'), name);
  }
  const preflight = commands('preflight');
  assert(!preflight.some(command => command.includes('proofs/relation-pipeline/history.mjs')));
  assert.equal(preflight.at(-1), 'node scripts/ci-preflight.mjs');
  assert(!preflight.some(command => /sleep|check:spec|run\.mjs all/u.test(command)));
});
test('pinned actionlint checks every workflow before expensive fan-out', t => {
  const steps = jobs.preflight.steps;
  const step = steps.find(step => step.name === 'Check all workflows with pinned actionlint');
  assert(step);
  const command = workflowCommands(t, ['curl']);
  command.install('sha256sum', '#!/bin/sh\nread -r digest file\n' +
    'test "$digest" = 8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8\n');
  const lint = join(command.root, 'lint.mjs');
  const yaml = new URL(import.meta.resolve('yaml')).pathname;
  writeFileSync(lint, `import assert from 'node:assert/strict';
    import {parseDocument} from ${JSON.stringify(yaml)};
    import {readFileSync, readdirSync} from 'node:fs';
    assert(process.argv.slice(2).every(arg => ['-oneline', '-shellcheck=', '-pyflakes='].includes(arg)));
    for (const file of readdirSync('.github/workflows')) {
      const document = parseDocument(readFileSync('.github/workflows/' + file, 'utf8'));
      if (document.errors.length) process.exit(7);
    }
  `);
  command.install('tar', '#!/bin/sh\nwhile [ "$1" != "-C" ]; do shift; done\n' +
    'printf "#!/bin/sh\\nexec \"%s\" \"%s\" \"\\$@\"\\n" "$ACTQL_FIXTURE_NODE" "$ACTQL_LINT" > "$2/actionlint"\n' +
    'chmod +x "$2/actionlint"\n');
  const target = join(command.root, '.github/workflows');
  mkdirSync(target, {recursive: true});
  for (const damaged of [false, true]) {
    writeFileSync(join(target, 'ci.yml'), damaged ? 'jobs: [broken' : 'jobs: {}');
    const trial = command.run('rm -rf "$RUNNER_TEMP/actionlint-1.7.12"\n' + step.run +
      '\nprintf "admitted\\n"', {env: {ACTQL_LINT: lint}});
    assert.equal(trial.status, damaged ? 7 : 0, trial.stderr);
    assert(trial.calls[0].argv.some(arg => arg.endsWith('/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz')));
    assert.equal(trial.stdout.includes('admitted'), !damaged);
  }
});
test('operation evidence consistency is mandatory admission without changing the full plan', t => {
  const calls = (run: string | undefined) => parseCommands(run).commands.map(command => command.argv);
  const preflight = jobs.preflight.steps;
  const file = 'scripts/pure-operation-inventory.test.mjs';
  const prepare = preflight.findIndex(step => calls(step.run).some(argv => argv[0] === 'npm' && argv[1] === 'ci'));
  const verify = preflight.findIndex(step => calls(step.run).some(argv => argv.includes(file)));
  assert(prepare >= 0 && verify > prepare);
  const {scripts}: {scripts: Record<string, string>} = JSON.parse(
    readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  assert(calls(scripts['check:aoa']).some(argv => argv.includes(file)));
  const spec = jobs.spec.steps.find(step => calls(step.run).some(argv => argv.includes('check:spec-after-preflight')));
  assert(spec?.run);
  const command = workflowCommands(t, ['node', 'npm']);
  const actual = fileURLToPath(new URL('./pure-operation-inventory.test.mjs', import.meta.url));
  const injection = join(command.root, 'evidence-input.mjs');
  writeFileSync(injection, `import fs from 'node:fs';
    import {syncBuiltinESMExports} from 'node:module';
    const readFileSync = fs.readFileSync;
    fs.readFileSync = (path, ...args) => process.env.ACTQL_INVALID_EVIDENCE === 'yes' &&
      String(path).endsWith('/docs/design/pure-operation-test-inventory.md') ? '' : readFileSync(path, ...args);
    syncBuiltinESMExports();
  `);
  renameSync(join(command.root, 'bin/node'), join(command.root, 'bin/record-node'));
  command.install('node', '#!/bin/sh\nrecord-node "$@" || exit $?\n' +
    'if [ "$1" = "--test" ] && [ "$2" = "scripts/pure-operation-inventory.test.mjs" ]; then\n' +
    '  exec "$ACTQL_FIXTURE_NODE" --import "$ACTQL_EVIDENCE_INPUT" --test "$ACTQL_EVIDENCE_SUITE"\nfi\n');
  for (const malformed of [false, true]) {
    const result = command.run([preflight[prepare].run, preflight[verify].run, spec.run].join('\n'),
      {env: {ACTQL_EVIDENCE_SUITE: actual, ACTQL_EVIDENCE_INPUT: injection,
        ACTQL_INVALID_EVIDENCE: malformed ? 'yes' : 'no'}});
    assert.equal(result.status, malformed ? 1 : 0, result.stderr + result.stdout);
    assert(result.calls[0].argv.includes('ci'));
    assert(result.calls[1].argv.includes(file));
    assert.equal(result.calls.some(call => call.argv.includes('check:spec-after-preflight')), !malformed);
  }
  const selection = selectTargets([
    'scripts/fixtures/graph-profile-classification.json',
    'src/program_check/check.mbt',
  ]);
  assert.equal(selection.profile, 'full');
  assert.deepEqual(selection.targets, ['js', 'wasm', 'native']);
  assert.equal(selection.macos, false);
  const results: Record<string, Outcome> = Object.fromEntries(gateJobs.map(name =>
    [name, {result: ['focused-tests', 'health-quick', 'native-macos', 'python-native-linux'].includes(name) ? 'skipped' : 'success'}]));
  results['python-wheels'].outputs = {'linux-x64': merge};
  const plan = {sourceRevision: merge, selection};
  const context = {sourceRevision: merge, event: 'pull_request'};
  verifyGate(plan, results, context);
  const rejected = Object.fromEntries(gateJobs.map(name => [name, {
    result: name === 'select-targets' ? 'success' : name === 'preflight' ? 'failure' : 'skipped',
  }]));
  assert.throws(() => verifyGate(plan, rejected, context), /preflight: expected success/u);
});
test('failed, skipped, cancelled or missing preflight cannot become a passing final gate', () => {
  const selection = selectTargets(['.github/workflows/ci.yml']);
  const results: Record<string, Outcome> = Object.fromEntries(gateJobs.map(name => [name, {
    result: ['focused-tests', 'health-quick'].includes(name) ? 'skipped' : 'success',
  }]));
  results['python-wheels'].outputs = {'linux-x64': merge, 'darwin-arm64': merge};
  const plan = {sourceRevision: merge, selection};
  const context = {sourceRevision: merge, event: 'pull_request'};
  verifyGate(plan, results, context);
  for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
    assert.throws(() => verifyGate(plan, {...results, preflight: {result}}, context), /preflight/u);
  }
  delete results.preflight;
  assert.throws(() => verifyGate(plan, results, context), /inventory/u);
});

function mainFixture(event = 'push'): MainFixture {
  return {context: {...env, GITHUB_EVENT_NAME: event, GITHUB_REF: 'refs/heads/main',
    GITHUB_REPOSITORY_ID: '12', GITHUB_WORKFLOW_SHA: merge, GITHUB_WORKFLOW_REF: 'actql/actql/.github/workflows/ci.yml@refs/heads/main'},
  body: {ref: 'refs/heads/main', after: merge, deleted: false,
    repository: {id: 12, full_name: 'actql/actql', visibility: 'public', private: false}}};
}
test('authenticated fixed main push and dispatch finish despite later main advancement', async () => {
  for (const event of ['push', 'workflow_dispatch', 'schedule']) {
    const {context, body} = mainFixture(event);
    let lookups = 0;
    assert.deepEqual(await assertCurrentRevision(context, body, async () => { lookups++; return newer; },
      {checkoutRevision: merge}), {ref: 'heads/main', revision: merge});
    assert.equal(lookups, 0, 'moving main must not invalidate this immutable event checkout');
  }
});
test('fixed main exception rejects missing or conflicting event, repository, workflow and checkout identities', async () => {
  for (const mutate of [
    f => { f.body.after = newer; }, f => { f.context.GITHUB_WORKFLOW_SHA = newer; }, f => { f.body.ref = 'refs/heads/feature'; },
    f => { f.body.deleted = true; }, f => { delete f.body.deleted; },
    f => { f.body.repository!.id = 13; }, f => { f.body.repository!.full_name = 'fork/actql'; },
    f => { delete f.body.repository; }, f => { f.context.GITHUB_REPOSITORY_ID = ''; },
    f => { f.context.GITHUB_WORKFLOW_REF = 'actql/actql/.github/workflows/ci.yml@refs/heads/feature'; },
    f => { f.body.repository!.private = true; }, f => { delete f.body.repository!.visibility; },
    f => { f.body.inputs = {performance_matrix: true}; },
    f => { f.body.inputs = {packed_query_evidence_probe: 'true'}; },
  ] satisfies ((f: MainFixture) => void)[]) {
    const f = mainFixture(); mutate(f);
    await assert.rejects(assertCurrentRevision(f.context, f.body, async () => merge, {checkoutRevision: merge}));
  }
  const {context, body} = mainFixture();
  for (const checkoutRevision of [null, newer, 'invalid']) {
    await assert.rejects(assertCurrentRevision(context, body, async () => merge, {checkoutRevision}));
  }
});

test('PR admission requires the tested merge checkout while retaining its distinct head identity', async () => {
  for (const checkoutRevision of [null, head, newer]) {
    await assert.rejects(assertCurrentRevision(env, payload, async () => head,
      {checkoutRevision}), /Checkout differs/u);
  }
  const forkPayload = {...payload, pull_request: {...payload.pull_request,
    head: {...payload.pull_request.head, repo: {full_name: 'contributor/actql'}},
    base: {sha: newer, repo: {full_name: 'actql/actql'}}}};
  const checked = await assertCurrentRevision(env, forkPayload, async (repository, ref) => {
    assert.equal(repository, 'actql/actql');
    assert.equal(ref, 'pull/123/head');
    return head;
  }, {checkoutRevision: merge});
  assert.equal(checked.revision, head);
});

test('scheduled deep validation is pinned to authenticated main and cannot admit a working branch', async () => {
  const f = mainFixture('schedule');
  await assertCurrentRevision(f.context, f.body, () => { throw Error('must not query moving main'); }, {checkoutRevision: merge});
  for (const mutate of [
    f => { f.context.GITHUB_REF = 'refs/heads/feature'; },
    f => { f.context.GITHUB_WORKFLOW_SHA = newer; },
    f => { f.body.repository!.id = 13; },
    f => { f.body.repository!.private = true; },
  ] satisfies ((f: MainFixture) => void)[]) {
    const f = mainFixture('schedule'); mutate(f);
    await assert.rejects(assertCurrentRevision(f.context, f.body, async () => merge, {checkoutRevision: merge}));
  }
});
