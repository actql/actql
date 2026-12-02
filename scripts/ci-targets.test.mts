import {nativeCoreLinuxCommonPartitions} from './test-native-core-linux-common.mjs';
import {nativeCoreCiPartitions} from './ci-core-partitions.mjs';
import assert from 'node:assert/strict';
import {existsSync, readFileSync, mkdtempSync, mkdirSync, rmSync, writeFileSync, chmodSync, symlinkSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import type {SpawnSyncReturns} from 'node:child_process';
import {runInNewContext} from 'node:vm';
import test from 'node:test';
import {parse} from 'yaml';
import {parse as parseModule} from 'acorn';
import ts from 'typescript';
import {pullRequestDraft, readChanges, selectTargets, validateSelection, verifyGate, maintenanceFiles, documentationFiles, gateJobs, pythonWheelAcceptanceRequired, pythonWheelMatrix, pythonWheelPreparationOnly, deepProofRequired, differentialInput, gateJobRequired, readPushChanges, toolingRoots} from './ci-targets.mjs';
import type {CiPlan} from './ci-targets.mjs';
import {occurrences} from './check-owned-contract-versions.mjs';
import {prepareNativeRuntimeBundle} from './native-runtime-bundle-fixture.mjs';
import {readCiInput} from './ci-input.mjs';

import type {TestContext} from 'node:test';

type WorkflowStep = {
  name?: string; id?: string; if?: string; uses?: string; run?: string; shell?: string;
  env: Record<string, string>;
  with: Record<string, string>;
  timeoutMinutes?: number;
  'timeout-minutes'?: number;
  'continue-on-error'?: boolean;
};
type WorkflowJob = {
  name?: string; if: string; uses?: string; steps: WorkflowStep[];
  permissions?: Record<string, string>;
  needs: string[]; outputs: Record<string, string>; env?: Record<string, string>;
  strategy: {'fail-fast': boolean; matrix: {target: string; partition: string[];
    exclude: {target: string; partition: string}[]}};
  'runs-on': string; 'timeout-minutes': number | string; 'continue-on-error'?: boolean;
};
type CIWorkflow = {
  permissions: Record<string, string>;
  concurrency: {group: string; 'cancel-in-progress': string; queue?: string};
  jobs: Record<string, WorkflowJob>;
  on: {pull_request: {types: string[]}; schedule: {cron: string}[];
    workflow_dispatch: {inputs: Record<string, {type: string; description: string; default?: boolean}>};
    pull_request_target?: never; workflow_run?: never; merge_group?: never};
};
type NativeGroup = {name: string; steps: WorkflowStep[]; timeoutMinutes: number};
type Selection = ReturnType<typeof selectTargets>;
type GateNeeds = Parameters<typeof verifyGate>[1];
type SelectionMutation = Partial<Omit<Selection, 'profile' | 'maintenanceChanges'>> & {
  profile?: string;
  paths: string[];
  maintenanceChanges: Selection['maintenanceChanges'];
  extra?: boolean;
};

const all: Selection['targets'] = ['js', 'wasm', 'native'];
const workflow: CIWorkflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
const {jobs} = workflow;
const nativeGroups: Record<string, NativeGroup[]> = JSON.parse(
  readFileSync(new URL('./ci-native-background-groups.json', import.meta.url), 'utf8'));
const nativeWorkload = (family: string) => jobs[family + '-workloads'];
const nativeCases = (family: string) => [...nativeWorkload(family).steps,
  ...nativeGroups[family].flatMap(group => group.steps.map(step => ({...step, 'timeout-minutes': step.timeoutMinutes})))];
const nativeCaseCondition = (family: string, step: WorkflowStep) => step.if ??
  nativeWorkload(family).steps.find(value => value.id === 'native-background-start')!.if;

function nativeScratchSourceFixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-native-scratch-source-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const repository = join(root, 'checkout'), runner = join(root, 'runner-temp');
  mkdirSync(repository);mkdirSync(runner);
  const git = (args: readonly string[]) => {
    const result = spawnSync('git', args, {cwd: repository, encoding: 'utf8', timeout: 5000});
    assert.equal(result.error, undefined);assert.equal(result.status, 0, result.stderr);
    return result.stdout;
  };
  git(['init', '--quiet']);
  writeFileSync(join(repository, 'source.txt'), 'Original tracked Source\n');
  git(['add', 'source.txt']);
  git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'Original Source']);
  const afterSourceAdmission = new Error('Source admitted before compiler selection');
  const prepare = () => prepareNativeRuntimeBundle(repository, join(root, 'bundle'), {
    platform: 'linux', arch: 'x64', moonHome: root,
    execute(command, args) {
      if (command === 'git') return git(args);
      assert.equal(command, 'sh');assert.deepEqual(args, ['-c', 'command -v clang']);
      // Stop before any compiler, producer, prepared artifact or Native Runtime.
      throw afterSourceAdmission;
    },
  });
  return {repository, runner, git, prepare, afterSourceAdmission};
}

test('Linux Native scratch output leaves Source clean for delayed bundle admission', t => {
  const f = nativeScratchSourceFixture(t);
  const step = jobs['native-http'].steps.find(row => row.name === 'Test Node-free native storage publication and control');
  const scratch = step!.env.ACTQL_TEST_SCRATCH_ROOT
    .replaceAll('${{ github.workspace }}', f.repository)
    .replaceAll('${{ runner.temp }}', f.runner);
  mkdirSync(scratch, {recursive: true});
  const original = mkdtempSync(join(scratch, 'native-http-'));
  writeFileSync(join(original, 'original-fixture-output.txt'), 'Retained original output\n');
  assert.throws(f.prepare, error => error === f.afterSourceAdmission);
  assert.equal(f.git(['status', '--porcelain']), '');
  assert.equal(readFileSync(join(original, 'original-fixture-output.txt'), 'utf8'), 'Retained original output\n');
});

test('Native bundle Source admission still refuses untracked checkout scratch output', t => {
  const f = nativeScratchSourceFixture(t);
  mkdirSync(join(f.repository, '.native-tests'));
  writeFileSync(join(f.repository, '.native-tests', 'original-output.txt'), 'Retained output\n');
  assert.throws(f.prepare, /Clean fixed bundle build Source required/u);
  assert.equal(f.git(['status', '--porcelain']), '?? .native-tests/\n');
});

test('preflight checks Native counter assignments before the build toolchain', () => {
  const steps = jobs.preflight.steps;
  const index = steps.findIndex(row =>
    row.name === 'Check Native diagnostic counter assignments before fan-out');
  assert.ok(index >= 0);
  assert.equal(steps[index].run, 'python3 scripts/test_native_timings.py CommandCounterMap');
  assert.ok(index < steps.findIndex(row => row.name === 'Install pinned MoonBit'));
  assert.ok(!jobs.native.needs.includes('preflight'));
});

test('early Source admission runs original recipes once and refuses plan publication on failure', t => {
  const steps = jobs['select-targets'].steps, select = steps.find(step => step.id === 'select');
  const recipes = ['check:contract-versions', 'check:client-types'];
  const preparation = steps.filter(step => step.run?.trim() === 'npm ci');
  assert.equal(preparation.length, 1, 'One canonical prepare emits typed command entrances');
  assert.equal(preparation[0].if, undefined);
  assert.equal(preparation[0]['continue-on-error'], undefined);
  const tools = steps.filter(step => step.uses?.startsWith('actions/setup-node@'));
  assert.equal(tools.length, 1);
  assert(steps.indexOf(tools[0]) < steps.indexOf(preparation[0]));
  for (const recipe of recipes) {
    const selected = Object.entries(jobs).flatMap(([job, value]) => (value.steps ?? [])
      .filter(step => step.run?.trim().split(/\s+/u).join(' ') === `npm run ${recipe}`)
      .map(step => ({job, step})));
    assert.equal(selected.length, 1, `${recipe}: missing or duplicated original recipe`);
    assert.equal(selected[0].job, 'select-targets');
    for (const docs of [false, true]) {
      const step = selected[0].step;
      const enabled = !step.if || runInNewContext(step.if.replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`), {steps: {'documentation-candidate': {outputs: {required: String(docs)}}}});
      assert.equal(enabled, recipe !== 'check:client-types' || !docs);
    }
    assert.notEqual(selected[0].step['continue-on-error'], true);
    assert(steps.indexOf(preparation[0]) < steps.indexOf(selected[0].step),
      `${recipe}: ignored runtime emit cannot be an unprepared entrance`);
    assert(steps.indexOf(selected[0].step) < steps.indexOf(select!));
  }
  const graph = steps.find(step => step.id === 'moon-candidate');
  assert(steps.indexOf(graph!) < steps.indexOf(select!));
  const prefix = steps.slice(0, steps.indexOf(select!) + 1).filter(step => step.run && (!step.if || runInNewContext(step.if.replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`),
    {steps: {'documentation-candidate': {outputs: {required: 'false'}}, 'moon-candidate': {outputs: {required: 'false'}}}})));
  const directory = mkdtempSync(join(tmpdir(), 'actql-source-admission-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true}));mkdirSync(bin);
  // Execute the actual YAML command prefix with closed recording command ports.
  // No npm installation, type sweep, compiler or target-selection scan runs.
  const record = `#!${process.execPath}\nconst fs = require('node:fs');
    const command = require('node:path').basename(process.argv[1]), args = process.argv.slice(2);
    fs.appendFileSync(process.env.CALLS, JSON.stringify({command,args})+'\\n');
    if(command==='npm') {
      const recipe=args[0]==='run'?args[1]:args[0];
      if(recipe===process.env.FAIL_RECIPE)process.exit(71);
      // This is a recording port for the successful canonical prepare, not an emit proof.
      if(args[0]==='ci')fs.writeFileSync(process.env.PREPARED,'canonical prepare returned');
      if(args[0]==='run'&&!fs.existsSync(process.env.PREPARED))process.exit(72);
    } else if(args.length===1 && args[0]==='scripts/ci-targets.mjs') {
      fs.appendFileSync(process.env.GITHUB_OUTPUT,'plan=recording-port\\n');
    }\n`;
  for (const command of ['npm', 'node']) writeFileSync(join(bin, command), record, {mode: 0o755});
  for (const failure of [...recipes, 'ci', '']) {
    const calls = join(directory, `calls-${failure || 'success'}`), output = join(directory, `output-${failure || 'success'}`);
    writeFileSync(output, '');
    const child = spawnSync('/bin/bash', ['-eo', 'pipefail', '-c', prefix.map(step => step.run).join('\n')], {
      cwd: directory, encoding: 'utf8', timeout: 5000,
      env: {...process.env, PATH: bin + ':/usr/bin:/bin', CALLS: calls, FAIL_RECIPE: failure,
        PREPARED: join(directory, `prepared-${failure || 'success'}`), GITHUB_OUTPUT: output},
    });
    assert.equal(child.error, undefined);assert.equal(child.signal, null);
    assert.equal(child.status, failure ? 71 : 0, child.stderr);
    const observed = readFileSync(calls, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const npmCalls = observed.filter(row => row.command === 'npm');
    for (const recipe of recipes) assert.equal(npmCalls.filter(row => row.args[1] === recipe).length,
      failure === 'ci' || recipe === recipes[1] && failure === recipes[0] ? 0 : 1);
    assert.equal(npmCalls.filter(row => row.args[0] === 'ci').length, 1);
    assert.equal(readFileSync(output, 'utf8').includes('plan='), failure === '');
    // A refused Source cannot start even the optional Moon discovery entrance.
    assert.equal(observed.some(row => row.args.includes('moon-graph-candidate')), failure === '');
  }
  const {scripts} = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {scripts: Record<string, string>};
  const [compiler, ...args] = scripts['check:client-types'].split(/\s+/u);
  assert.equal(compiler, 'tsc');
  const invocation = ts.parseCommandLine(args);
  assert.deepEqual(invocation.errors, []);
  assert.equal(typeof invocation.options.project, 'string');
  const root = fileURLToPath(new URL('../', import.meta.url));
  const config = ts.getParsedCommandLineOfConfigFile(join(root, invocation.options.project!), invocation.options, {
    ...ts.sys,
    onUnRecoverableConfigFileDiagnostic(diagnostic) {
      assert.fail(ts.flattenDiagnosticMessageText(diagnostic.messageText, '\n'));
    },
  });
  assert(config);
  assert.deepEqual(config.errors, []);
  assert.equal(config.options.strict, true);
  assert.equal(config.options.noEmit, true);
  assert.equal(config.options.skipLibCheck, false);
  assert(config.options.lib!.includes('lib.es2024.string.d.ts'));
  for (const required of ['packages/sdk/index.mts', 'packages/sdk/host-port.mts',
    'packages/client-wire/index.d.ts', 'scripts/fixtures/installed-connector-table.typecheck.mts']) {
    assert(config.fileNames.includes(join(root, required)), required);
  }
});

test('Linux Native profile compilers retain their commands and existing stack prerequisite', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-native-profile-stack-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const npm = join(root, 'npm');
  writeFileSync(npm, '#!/bin/sh\nprintf "%s:%s\\n" "$ACTQL_FIXTURE_STACK_KIB" "$*"\nexit "$ACTQL_FIXTURE_NPM_EXIT"\n');
  chmodSync(npm, 0o755);
  writeFileSync(join(root, 'node'), readFileSync(npm));
  chmodSync(join(root, 'node'), 0o755);
  for (const [job, name, command] of [
    ['native', 'Test Node-free native storage publication and control', 'scripts/test-native-http-client.mjs'],
    ['native-separated-network', 'Verify native direct and outbound-only Store profiles', 'check:native-separated-network'],
  ]) {
    assert.equal(jobs[job]['runs-on'], 'ubuntu-24.04');
    const step = (job === 'native' ? [...nativeCases('native'), ...jobs['native-http'].steps] : jobs[job].steps).find(row => row.name === name);
    assert.ok(step);
    assert.equal(step.if, undefined);
    assert.equal(step['continue-on-error'], undefined);
    assert.match(step.run!, /ulimit -S -s 65536\s+?(?:node |npm run )/u);
    // Observe exact shell ordering and child inheritance without starting a
    // Native compiler or changing the host shell's hard resource limit.
    const observe = 'ulimit() { test "$*" = "-S -s 65536" || return 93; ' +
      'export ACTQL_FIXTURE_STACK_KIB="$3"; }\n';
    for (const status of [0, 7]) {
      const result: SpawnSyncReturns<string> = spawnSync('bash', ['-eo', 'pipefail', '-c', observe + step.run], {
        cwd: root, encoding: 'utf8', timeout: 5000,
        env: {...process.env, PATH: root + ':' + process.env.PATH,
          ACTQL_FIXTURE_NPM_EXIT: String(status)},
      });
      assert.equal(result.error, undefined);
      assert.equal(result.signal, null);
      assert.equal(result.status, status, result.stderr);
      assert.equal(result.stdout.trim(), `65536:${job === 'native' ? command : `run ${command}`}`);
    }
  }
});

test('separated Native profiles each retain a required independent sixty-minute job', () => {
  const job = jobs['native-separated-network'];
  assert.equal(job.name, 'native-separated-network (${{ matrix.profile }})');
  assert.deepEqual(job.strategy, {'fail-fast': false, matrix: {profile: ['direct', 'store']}});
  assert.equal(job['timeout-minutes'], 60);
  assert.equal(job['continue-on-error'], undefined);
  assert.ok(jobs.check.needs.includes('native-separated-network'));
  const step = job.steps.find(row => row.name === 'Verify native direct and outbound-only Store profiles');
  assert.equal(step!.env.ACTQL_TEST_NATIVE_NETWORK_PROFILE, '${{ matrix.profile }}');
  assert.equal(step!.env.ACTQL_TEST_SCRATCH_ROOT, '${{ runner.temp }}/actql-native-network-${{ matrix.profile }}');
  assert.equal(step!.if, undefined);
  assert.equal(step!['continue-on-error'], undefined);
  const receipt = job.steps.find(row => row.name === 'Retain scoped Native preparation source and compiler receipts');
  assert.equal(receipt!.with.name,
    'native-scoped-preparation-${{ github.job }}-${{ matrix.profile }}-${{ github.run_id }}-${{ github.run_attempt }}');
  assert.equal(receipt!.if, 'always()');
  for (const extension of ['json', 'stdout', 'stderr']) {
    assert.ok(receipt!.with.path.includes('${{ runner.temp }}/native-scoped-preparation-${{ matrix.profile }}/**/*.' + extension));
  }
});

function separatedNetworkRoutingFixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-separated-routing-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const log = join(root, 'calls');
  writeFileSync(join(root, 'node'), '#!/bin/sh\n' +
    'entry="${1##*/}"\n' +
    'printf "node|%s|%s|%s\\n" "${ACTQL_TEST_NATIVE_APPLICATION_OUTPUT_ROUTE-}" "$entry" "$ACTQL_TEST_SCRATCH_ROOT" >> "$ACTQL_CALL_LOG"\n' +
    'if [ "${ACTQL_FIXTURE_FAIL-}" = "${ACTQL_TEST_NATIVE_APPLICATION_OUTPUT_ROUTE-}:$entry" ]; then exit 7; fi\n');
  chmodSync(join(root, 'node'), 0o755);
  // Explicit command ports observe the original shell routing. They perform
  // no privileged network operation, Native test, producer or physical probe.
  const ports = 'uname() { case "$1" in -s) echo Linux;; -m) echo x86_64;; *) return 91;; esac; }\n' +
    'ip() { return 92; }\niptables() { return 92; }\n' +
    'sudo() { printf "sudo|%s\\n" "$*" >> "$ACTQL_CALL_LOG"; case " $* " in *" curl "*) return 1;; esac; }\n' +
    'curl() { return 1; }\nsleep() { test "$*" = 1; }\nkill() { return 0; }\n';
  return (profile: string | undefined, fail = '') => {
    writeFileSync(log, '');
    const env: NodeJS.ProcessEnv = {...process.env, PATH: root + ':' + process.env.PATH,
      ACTQL_CALL_LOG: log, ACTQL_FIXTURE_FAIL: fail,
      ACTQL_TEST_SCRATCH_ROOT: join(root, 'scratch'), ACTQL_TEST_NATIVE_SITE_USER: 'fixture'};
    delete env.ACTQL_TEST_NATIVE_NETWORK_PROFILE;
    delete env.ACTQL_TEST_NATIVE_APPLICATION_OUTPUT_ROUTE;
    if (profile !== undefined) env.ACTQL_TEST_NATIVE_NETWORK_PROFILE = profile;
    const result = spawnSync('bash', ['-c', ports + 'source "$1"', '--',
      fileURLToPath(new URL('./test-native-separated-network.sh', import.meta.url))], {
      cwd: root, env, encoding: 'utf8', timeout: 5000,
    });
    assert.equal(result.error, undefined);
    assert.equal(result.signal, null);
    return {...result, calls: readFileSync(log, 'utf8').trim().split('\n').filter(Boolean), root};
  };
}

test('separated Native routing preserves both defaults and every selected full harness', t => {
  const run = separatedNetworkRoutingFixture(t);
  const expected = {
    direct: [['direct', 'test-native-http-client.mjs', 'direct']],
    store: [['store', 'test-native-http-client.mjs', 'store'], ['', 'test-native-runtime-bundle-cli.mjs', 'bundle']],
  };
  for (const profile of [undefined, 'both', 'direct', 'store']) {
    const result = run(profile);
    assert.equal(result.status, 0, result.stderr);
    const calls = result.calls.filter(line => line.startsWith('node|')).map(line => {
      const [, route, entry, scratch] = line.split('|');
      return [route, entry, scratch.slice(scratch.lastIndexOf('/') + 1)];
    });
    assert.deepEqual(calls, profile === 'direct' || profile === 'store'
      ? expected[profile] : [...expected.direct, ...expected.store], String(profile));
    const permit = result.calls.filter(line => /sudo\|ip netns exec .* iptables -I INPUT 1 .* -j ACCEPT$/u.test(line));
    const remove = result.calls.filter(line => /sudo\|ip netns exec .* iptables -D INPUT .* -j ACCEPT$/u.test(line));
    assert.equal(permit.length, profile === 'store' ? 0 : 1);
    // EXIT cleanup still retries removal after the direct transition (and
    // owns the sole removal attempt when the Store profile never opened it).
    assert.equal(remove.length, profile === 'store' ? 1 : 2);
    const direct = result.calls.findIndex(line => line.startsWith('node|direct|'));
    if (direct >= 0) {
      assert.ok(result.calls.indexOf(permit[0]) < direct);
      assert.ok(result.calls.indexOf(remove[0]) > direct);
    }
    const store = result.calls.findIndex(line => line.startsWith('node|store|'));
    if (store >= 0 && direct >= 0) assert.ok(result.calls.indexOf(remove[0]) < store);
  }
});

test('separated Native routing refuses unknown profiles and preserves child failure', t => {
  const run = separatedNetworkRoutingFixture(t);
  for (const profile of ['', 'unknown', 'DIRECT', 'direct,store']) {
    const result = run(profile);
    assert.equal(result.status, 2, profile);
    assert.match(result.stderr, /Unsupported Native network profile/u);
    assert.deepEqual(result.calls, []);
  }
  for (const [profile, fail, count] of [
    ['both', 'direct:test-native-http-client.mjs', 1],
    ['both', 'store:test-native-http-client.mjs', 2],
    ['store', ':test-native-runtime-bundle-cli.mjs', 2],
  ] as const) {
    const result = run(profile, fail);
    assert.equal(result.status, 7, result.stderr);
    assert.equal(result.calls.filter(line => line.startsWith('node|')).length, count);
    assert.ok(result.calls.some(line => /^sudo\|ip netns delete /u.test(line)), 'the original EXIT cleanup remains active');
  }
});

test('Native consumers retain selected original commands and collect independent failures after preparation', t => {
  const manifest = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {scripts: Record<string, string>};
  const expected = manifest.scripts['check:native-http-client'].split(' && ');
  const condition = "${{ !cancelled() && steps.native-preparation.outcome == 'success' }}";
  const root = mkdtempSync(join(tmpdir(), 'actql-native-independent-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const log = join(root, 'calls');
  writeFileSync(join(root, 'node'), '#!/bin/sh\nprintf "%s\\n" "$*" >> "$ACTQL_CALL_LOG"\n' +
    'exit "$ACTQL_FIXTURE_EXIT"\n');
  chmodSync(join(root, 'node'), 0o755);
  const linuxOwned = new Set([
    'node scripts/test-native-salesforce-effect-preview.mjs',
    'node scripts/test-native-remote-runtime.mjs',
    'node scripts/test-native-resident-site.mjs --effect-computation-only',
    'node scripts/test-native-resident-site.mjs --observation-replay-only',
    'node scripts/test-native-resident-site.mjs --release-recovery-only',
  ]);
  let selectedCount = 0;
  for (const name of ['native', 'native-macos']) {
    const selectedCommands = name === 'native-macos'
      ? [expected[0], ...expected.filter(command => !linuxOwned.has(command))] : expected;
    selectedCount += selectedCommands.length;
    const http = name === 'native' ? jobs['native-http'].steps.find(step => step.id === 'native-http')
      : nativeCases(name).find(step => step.id === 'native-http');
    const steps = [http,
      ...nativeCases(name).filter(step => step.id?.startsWith('native-') && step.id !== 'native-http' && step.name!.startsWith('Test '))]
      .sort((a, b) => expected.indexOf(a!.run!.trim().split('\n').at(-1)!) - expected.indexOf(b!.run!.trim().split('\n').at(-1)!));
    assert.deepEqual(steps.map(step => step!.run!.trim().split('\n').at(-1)), selectedCommands);
    assert.equal(new Set(steps.map(step => step!.env.ACTQL_TEST_SCRATCH_ROOT)).size, selectedCommands.length);
    const results = steps.map((step, index) => {
      assert.equal(name === 'native' && step!.id === 'native-http' ? step!.if : nativeCaseCondition(name, step!),
        name === 'native' && step!.id === 'native-http' ? undefined : condition);
      assert.equal(step!['continue-on-error'], undefined, 'a failed case must still fail the job');
      return spawnSync('bash', ['-eo', 'pipefail', '-c',
        (name === 'native' ? 'ulimit() { test \"$*\" = \"-S -s 65536\"; }\n' : '') + step!.run], {
        cwd: root, encoding: 'utf8', timeout: 5000,
        env: {...process.env, PATH: root + ':' + process.env.PATH,
          ACTQL_CALL_LOG: log, ACTQL_FIXTURE_EXIT: index === 0 ? '7' : '0'},
      });
    });
    assert.equal(results[0].status, 7, results[0].stderr);
    assert(results.slice(1).every(result => result.status === 0));
    assert(nativeWorkload(name).steps.find(step => step.id === 'native-preparation')!.run!
      .includes('prepare-native-runtime-bundle-fixture.mjs'));
  }
  assert.equal(readFileSync(log, 'utf8').trim().split('\n').length, selectedCount);
  for (const id of ['packed-materials', 'packed-redelivery', 'packed-output-report'])
    assert.equal(nativeCaseCondition('native', nativeCases('native').find(step => step.id === id)!), condition);
});

test('SQLite physical regressions require their prepared macOS Native owner', () => {
  const selection = selectTargets(['src/platform_native/sqlite/sqlite_stub.c'], {draft: false});
  assert.equal(selection.profile, 'full');
  assert.equal(gateJobRequired(selection, 'native-macos'), true);
  const selected = nativeCases('native-macos').filter(row =>
    row.run === 'node scripts/test-native-sqlite-read-statement.mjs');
  assert.equal(selected.length, 1, 'The actual SQLite regression command has one prepared owner');
  const [step] = selected;
  assert.equal(nativeCaseCondition('native-macos', step), "${{ !cancelled() && steps.native-preparation.outcome == 'success' }}");
  assert.equal(step['continue-on-error'], undefined);
  assert.equal(step['timeout-minutes'], 5);
  assert.equal(step.run, 'node scripts/test-native-sqlite-read-statement.mjs');
  assert(nativeWorkload('native-macos').steps.findIndex(row => row.id === 'native-background-start') >
    nativeWorkload('native-macos').steps.findIndex(row => row.id === 'native-preparation'));
  const runner = readFileSync(new URL('./test-native-sqlite-read-statement.mjs', import.meta.url), 'utf8');
  assert.match(runner, /ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION/u);
  const env = {...process.env};
  delete env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION;
  const missing = spawnSync(process.execPath, ['scripts/test-native-sqlite-read-statement.mjs'],
    {encoding: 'utf8', timeout: 5000, maxBuffer: 65536, env});
  assert.equal(missing.status, 1);
  assert(!missing.signal && !missing.error);
  assert.match(missing.stderr, /same job exact-source Native component preparation is required/u);
  const consumer = readFileSync(new URL('./native-sqlite-read-statement.test.mjs', import.meta.url), 'utf8');
  assert.match(consumer, /prepareNativeRuntimeBundleLibraries/u);
  assert.match(consumer, /preparation: process\.env\.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION/u);
  assert.match(consumer, /xcrun', \['--show-sdk-path'\]/u);
  assert.doesNotMatch(consumer, /MacOSX26\.2\.sdk|CommandLineTools\/usr\/bin\/clang/u);
  const compiler = readFileSync(new URL('./prepare-native-sqlite-read-statement-fixture.py', import.meta.url), 'utf8');
  assert(compiler.includes('sqlite-component/fixtures/read_statement.c'));
  assert(!compiler.includes("'component.c'"), 'The consumer compiles no replacement engine/component');
  assert(!compiler.includes('urlopen'), 'The consumer downloads no replacement input');
});

test('macOS HTTP retains its original command under shared preparation and a mandatory joined outcome', t => {
  const workload = nativeWorkload('native-macos');
  assert.equal(workload['runs-on'], 'macos-15');
  const runtime = nativeGroups['native-macos'].find(group => group.name === 'runtime');
  const http = runtime!.steps.find(step => step.id === 'native-http');
  assert(http);
  assert.equal(http.run, 'node scripts/test-native-http-client.mjs\n');
  assert.equal(http.timeoutMinutes, 115);
  assert.deepEqual(http.env, {ACTQL_TEST_SCRATCH_ROOT: '${{ runner.temp }}/native-tests/native-http',
    ACTQL_TEST_NATIVE_HTTP_FOCUS: 'http-packages', ACTQL_TEST_PRESERVE_SCRATCH: '1',
    ACTQL_TEST_NATIVE_HTTP_SOURCE_OWNER: 'linux-http+darwin-core-source'});
  const controls = nativeGroups['native-macos'].flatMap(group => group.steps)
    .filter(step => step.id === 'native-http-controls');
  assert.equal(controls.length, 1);
  assert.equal(controls[0].run, http.run);
  assert.equal(controls[0].timeoutMinutes, http.timeoutMinutes);
  assert.deepEqual(controls[0].env, {ACTQL_TEST_SCRATCH_ROOT: '${{ runner.temp }}/native-tests/native-http-controls',
    ACTQL_TEST_NATIVE_HTTP_FOCUS: 'http-controls', ACTQL_TEST_PRESERVE_SCRATCH: '1'});
  assert.equal(nativeCases('native-macos').filter(step => step.id === 'native-http').length, 1);
  assert.equal(workload.outputs['native-http-result'], '${{ steps.native-background.outputs.native-http-result }}');
  const gate = jobs['native-http-macos'];
  assert.deepEqual(gate.needs, ['select-targets', 'native-macos-workloads', 'native-http', 'core']);
  assert.equal(gate['runs-on'], 'ubuntu-24.04');
  assert.match(gate.if, /always\(\)/u);
  assert.equal(gate['timeout-minutes'], 5);
  assert.equal(gate['continue-on-error'], undefined);
  assert.equal(gate.steps.length, 1, 'No second compiler/toolchain/component producer is selected');
  const selected = gate.steps[0];
  assert.equal(selected.env.WORKLOAD_RESULT, '${{ needs.native-macos-workloads.result }}');
  assert.equal(selected.env.HTTP_RESULT, '${{ needs.native-macos-workloads.outputs.native-http-result }}');
  for (const workloadResult of ['success', 'failure', 'cancelled', 'skipped', ''])
    for (const httpResult of ['success', 'failure', 'unexecuted', 'skipped', '']) {
      const result = spawnSync('bash', ['-eo', 'pipefail', '-c', selected.run!], {
        encoding: 'utf8', timeout: 5000,
        env: {...process.env, WORKLOAD_RESULT: workloadResult, HTTP_RESULT: httpResult,
          LINUX_HTTP_RESULT: 'success', DARWIN_CORE_RESULT: 'success', CORE_TARGETS: '["js","wasm","native"]'},
      });
      assert.equal(result.error, undefined); assert.equal(result.signal, null);
      assert.equal(result.status, workloadResult === 'success' && httpResult === 'success' ? 0 : 1);
    }
  assert(jobs['native-macos'].needs.includes('native-http-macos'));
  assert(jobs['native-macos'].needs.includes('native-macos-workloads'));
});

test('Native aggregate steps receive only required results when the selector plan exceeds the exec limit', () => {
  const aggregates = {
    native: {
      WORKLOADS_RESULT: 'native-workloads',
      HTTP_RESULT: 'native-http',
      INSTALLED_RESULT: 'native-cli-linux-local-installed',
      MOCK_RESULT: 'native-cli-linux-local-mock',
    },
    'native-macos': {
      WORKLOADS_RESULT: 'native-macos-workloads',
      HTTP_RESULT: 'native-http-macos',
    },
  };
  for (const [name, bindings] of Object.entries(aggregates)) {
    const job = jobs[name], step = job.steps[0];
    const required = Object.values(bindings);
    assert.deepEqual(job.needs, ['select-targets', ...required]);
    assert.deepEqual(step.env, Object.fromEntries(Object.entries(bindings)
      .map(([key, dependency]) => [key, '${{ needs.' + dependency + '.result }}'])));
    const needs: Record<string, NonNullable<GateNeeds[string]>> = {'select-targets': {result: 'success', outputs: {moon_test_plan: 'x'.repeat(192 * 1024)}},
      ...Object.fromEntries(required.map(dependency => [dependency, {result: 'success'}]))};
    assert(Buffer.byteLength(JSON.stringify(needs)) > 128 * 1024);
    const run = () => {
      const inputs = Object.fromEntries(Object.entries(step.env).map(([key, expression]) => {
        const matched = /^\$\{\{ needs\.([a-z-]+)\.result \}\}$/u.exec(expression);
        assert(matched);
        const [, dependency] = matched;
        return [key, needs[dependency].result ?? ''];
      }));
      assert(Buffer.byteLength(JSON.stringify(inputs)) < 512);
      const result = spawnSync('bash', ['-eo', 'pipefail', '-c', step.run!], {
        encoding: 'utf8', timeout: 5000, env: {...process.env, ...inputs},
      });
      assert.equal(result.error, undefined);
      assert.equal(result.signal, null);
      return result;
    };
    assert.equal(run().status, 0, name);
    for (const dependency of required) for (const failure of ['failure', 'cancelled', 'skipped', undefined]) {
      needs[dependency].result = failure;
      const result = run();
      assert.equal(result.status, 1, `${name}/${dependency}/${failure}`);
      assert.equal(result.stderr.trim(), `${dependency}: ${failure ?? 'missing'}`);
      needs[dependency].result = 'success';
    }
  }
});

test('Native retained verification builds exactly its checked release module inventory', () => {
  const step = nativeCases('native').find(step => step.name === 'Verify registered Native retained product path');
  assert(step);
  const source = readFileSync(new URL('../benchmarks/retained-results/release-artifacts.mjs', import.meta.url), 'utf8');
  const inventory = /const modules = Object\.freeze\((\[[\s\S]*?\])\);/u.exec(source);
  assert(inventory, 'the original checked release inventory must remain explicit');
  const modules: string[] = Array.from(runInNewContext(inventory[1]) as Iterable<string>);
  assert(modules.length > 0);
  const targets = modules.map(path => 'src/' + path.slice(0, path.lastIndexOf('/')));
  assert.equal(new Set(targets).size, targets.length);
  const commands = step.run!.replace(/\\\n\s*/gu, ' ').trim().split('\n').map(line => line.trim().replace(/\s+/gu, ' '));
  assert.deepEqual(commands[0].split(/\s+/u), ['moon', 'build', '--target', 'js', '--release', ...targets]);
  assert.equal(nativeCaseCondition('native', step),
    "${{ !cancelled() && steps.native-preparation.outcome == 'success' && steps.native-background.outcome == 'success' }}");
  assert.deepEqual(commands.slice(1), [
    'moon build src/cmd/native_retained_case_probe --target native --release',
    'node benchmarks/retained-results/native-case-probe.mjs native-acquisition-full-validation-low-selectivity/narrow/100',
    'node benchmarks/retained-results/native-case-probe.mjs fixed-join-count-shrinking-intermediate/narrow/1000',
    'node benchmarks/retained-results/native-estimate-calibration.mjs native-acquisition-full-validation-low-selectivity/narrow/1000 native-acquisition-full-validation-low-selectivity/narrow/100 "$RUNNER_TEMP/native-retained-calibration.json"',
    'ACTQL_NATIVE_CALIBRATION_PROFILE="$RUNNER_TEMP/native-retained-calibration.json" node scripts/test-native-direct-pair.mjs',
  ]);
});

test('normal lint executes installed-interface correspondence controls once', () => {
  const file = 'scripts/installed-interface-correspondence.test.mjs';
  const owners = Object.entries(jobs).flatMap(([job, value]) => (value.steps ?? [])
    .filter(step => step.run?.split(/\s+/u).includes(file)).map(step => ({job, step})));
  assert.equal(owners.length, 1);
  const [{job, step}] = owners;
  assert.equal(job, 'lint');
  const args = step.run!.trim().split(/\s+/u);
  assert.deepEqual(args.slice(0, 2), ['node', '--test']);
  assert.equal(args.filter(value => value === file).length, 1);
  for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(step, profile), true);
  for (const profile of ['draft', 'draft-focused', 'documentation']) assert.equal(draftStepEnabled(step, profile), false);
  assert.equal(step['continue-on-error'], undefined);
});

test('normal lint executes behavioral operation performance assessment tests', () => {
  const collectors = jobs.lint.steps.filter(row => row.run === 'npm run test:operation-performance-collectors');
  const policies = jobs.lint.steps.filter(row => row.run === 'npm run test:operation-performance-policy');
  assert.equal(collectors.length, 1);
  assert.equal(policies.length, 1);
  const [step] = collectors, [policy] = policies;
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused']) assert.equal(draftStepEnabled(policy, profile), true);
  assert.equal(draftStepEnabled(policy, 'documentation'), false);
  for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(step, profile), true);
  for (const profile of ['draft', 'draft-focused', 'documentation']) assert.equal(draftStepEnabled(step, profile), false);
  // These tests validate raw samples, frame counts, faults and incomplete
  // evidence. Running them is not an ordinary-package performance result.
  assert.ok(jobs.host.steps.some(row => row.run === 'npm run check:checkpoint-runtime'));
  const observations = jobs.host.steps.filter(row => row.run === 'npm run test:host-observations');
  assert.equal(observations.length, 1);
  assert.equal(observations[0].if, "${{ !cancelled() && steps.host-runtime-preparation.outcome == 'success' }}");
});

test('normal lint executes ordinary process collector protocol tests', () => {
  const selected = jobs.lint.steps.filter(row => row.run === 'python3 -I -B scripts/benchmark-ordinary-processes.test.py');
  assert.equal(selected.length, 1);
  const [step] = selected;
  for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(step, profile), true);
  for (const profile of ['draft', 'draft-focused', 'documentation']) assert.equal(draftStepEnabled(step, profile), false);
  assert.equal(step['continue-on-error'], undefined);
  // Process fixtures exercise the collector and package fence, not product speed.
});

test('normal Host CI executes bounded Journal preparation and cursor regressions', () => {
  const files = ['adapters/host-node/client-request-journal-sql-bounds.test.mjs',
    'adapters/host-node/client-request-journal-execution-bounds.test.mjs',
    'adapters/host-node/client-request-journal-wal-bounds.test.mjs',
    'adapters/host-node/client-request-journal-fresh-schema.test.mjs'];
  for (const file of files) {
    const owners = jobs.host.steps.filter(row => row.run?.split(/\s+/u).includes(file));
    assert.equal(owners.length, 1, file);
    const [step] = owners, args = step.run!.split(/\s+/u);
    assert.deepEqual(args.slice(0, 2), ['node', '--test']);
    assert.equal(args.filter(value => value === file).length, 1, file);
    assert.equal(step.if, "${{ !cancelled() && steps.host-runtime-preparation.outcome == 'success' }}");
    assert.equal(step['continue-on-error'], undefined);
  }
});

test('normal Host CI checks real connector initialization after its ordinary runtime build', () => {
  const steps = jobs.host.steps;
  const build = steps.findIndex(row => row.name === 'Build runtime packages without prebuilt bundles');
  const index = steps.findIndex(row => row.name === 'Test actual bound connector initialization and cleanup');
  assert.ok(build >= 0 && index > build);
  assert.equal(steps[index].run, 'node --test adapters/host-node/installed-bound-construction.actual.test.mjs adapters/host-node/installed-bound-construction-failures.actual.test.mjs adapters/host-node/installed-source-construction-geometry.test.mjs');
  assert.equal(steps[index].if, "${{ !cancelled() && steps.cold-runtime-preparation.outcome == 'success' }}");
  assert.equal(steps[index]['continue-on-error'], undefined);
  // These cases use actual Core/Resource/registration and temporary SQLite,
  // not live provider credentials or another runtime build/cleanup substitute.
});

test('Host collection retains original command bodies and their actual build prerequisites', () => {
  const {scripts} = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {scripts: Record<string, string>};
  const steps = jobs.host.steps;
  const step = (name: string) => {
    const found = steps.filter(row => row.name === name);
    assert.equal(found.length, 1, name);
    return found[0];
  };
  const commands = (name: string) => scripts[name].split(' && ');
  const retained = commands('check:retained-boundary');
  const publication = commands('check:publication-runtime');
  assert.equal(retained[0], publication[0]);
  const sharedBuild = step('Prepare the shared Host runtime').run!.trim().split(/\s+/u);
  for (const prerequisite of retained[0].trim().split(/\s+/u)) {
    assert(sharedBuild.includes(prerequisite), `Missing shared Host build prerequisite: ${prerequisite}`);
  }
  const retainedArguments = retained[1].trim().split(/\s+/u);
  const storageArguments = step('Test bounded retained storage and process lifecycle').run!.trim().split(/\s+/u);
  assert.deepEqual(storageArguments.slice(0, 2), ['node', '--test']);
  assert(storageArguments.slice(2).every(argument => argument.endsWith('.test.mjs')),
    'Run each selected whole test file without name/skip filters');
  for (const file of new Set([...retainedArguments.slice(2),
    'adapters/host-node/client-original-plan-control.test.mjs',
    'adapters/host-node/dispatch-failure-observation.test.mjs'])) {
    assert.equal(storageArguments.filter(argument => argument === file).length, 1, file);
  }
  assert.equal(step('Test prepared holder cleanup owner').run, retained[2]);
  assert.equal(step('Test portable publication control with the durable Store').run, publication[1]);
  assert.equal(step('Test original publication owned extents').run, publication[2]);
  const ownedHost = commands('check:publication-owned-host');
  assert.deepEqual(ownedHost.length, 2);
  assert.equal(publication[3], 'npm run check:publication-owned-host');
  assert.equal(step('Test original publication Host extents').run, ownedHost[0]);
  assert.equal(step('Test original publication Host callers').run, ownedHost[1]);
  const runHost = commands('check:run-host-core');
  assert.equal(runHost.length, 4);
  assert.equal(step('Prepare the Run Host runtime').run, runHost[0]);
  assert.equal(step('Check Run Host types').run, runHost[1]);
  assert.equal(step('Test portable Run Host compilation package').run, runHost[2]);
  assert.equal(step('Test packed Run Host compilation package').run, runHost[3]);
  assert.equal(step('Test original Local result authorization').run,
    'node --test adapters/host-node/local-result-authorization.test.mjs adapters/host-node/local-result-read-workspace.actual.test.mjs adapters/host-node/local-result-read-wire-workspace.test.mjs adapters/host-node/local-result-metadata-demand.actual.test.mjs adapters/host-node/local-result-read-policy.test.mjs adapters/host-node/ordinary-local-account.test.mjs adapters/host-node/ordinary-mock-account-profile-history.test.mjs');
  const wireWorkspace = 'adapters/host-node/local-result-read-wire-workspace.test.mjs';
  assert.equal(step('Test original Local result authorization').run!.split(/\s+/u).filter(value => value === wireWorkspace).length, 1);
  assert.equal(steps.filter(row => row.run?.split(/\s+/u).includes(wireWorkspace)).length, 1);
  assert.equal(step('Test original Local result authorization')['continue-on-error'], undefined);
  assert.equal(steps.filter(row => row.run?.includes('ordinary-local-account.test.mjs')).length, 1,
    'Actual standard Account bootstrap/current cases run once behind the existing runtime preparation');
  assert.equal(steps.filter(row => row.run?.includes('ordinary-mock-account-profile-history.test.mjs')).length, 1,
    'Mock Account observation, override and saved-original cases run in the existing Account lane');
  assert.equal(step('Test original Local Source inventory and lookup policy').run,
    'node --test adapters/host-node/ordinary-source-inventory.test.mjs adapters/host-node/local-files-lookup-policy.test.mjs');
  assert.equal(step('Test original Local Source inventory and lookup policy').if,
    "${{ !cancelled() && steps.host-runtime-preparation.outcome == 'success' }}");
  assert.equal(steps.filter(row => row.run?.includes('ordinary-source-inventory.test.mjs')).length, 1,
    'Original Source inventory cases use existing Host preparation without another supplier');
  assert.equal(step('Test original Model registration and material inventories').run,
    'node --test adapters/host-node/installed-model-registration-snapshot.test.mjs adapters/host-node/request-model-material-resources.test.mjs');
  assert.equal(step('Test original Model registration and material inventories').if,
    "${{ !cancelled() && steps.host-runtime-preparation.outcome == 'success' }}");
  assert.equal(steps.filter(row => row.run?.includes('request-model-material-resources.test.mjs')).length, 1,
    'Original Model metadata cases use existing Host preparation without another supplier');
  assert.equal(steps.filter(row => row.run?.split(/\s+/u).includes('src/connectors_builtin_node')).length, 1,
    'the required Common entry is prepared once for both original consumers');
});

test('Host independent failures are collected while failed prerequisites and cancellation stop consumers', () => {
  const steps = jobs.host.steps;
  const prerequisites = {
    'host-toolchain': new Set(['host-runtime-preparation']),
    'remote-site-preparation': new Set(['Test durable Remote Site dispatch admission',
      'Test packed Remote coordinator', 'Test original holder terminal facade']),
    'run-host-preparation': new Set(['Check Run Host types',
      'Test portable Run Host compilation package', 'Test packed Run Host compilation package',
      'Test original Local result authorization']),
    'cold-runtime-preparation': new Set(['Test actual bound connector initialization and cleanup',
      'Test ordinary Project Source and STORE original recovery']),
  };
  const setup = steps.find(row => row.id === 'host-toolchain');
  assert.equal(setup!.uses, './.github/actions/setup-toolchain');
  assert.equal(setup!.if, undefined);
  for (const row of steps.filter(row => row.run)) {
    const preparation = Object.entries(prerequisites).find(([, names]) =>
      (row.id !== undefined && names.has(row.id)) || (row.name !== undefined && names.has(row.name)))?.[0] ?? 'host-runtime-preparation';
    assert.equal(row.if, '${{ !cancelled() && steps.' + preparation + ".outcome == 'success' }}", row.name);
    assert.equal(row['continue-on-error'], undefined, row.name);
    const expression = row.if.slice(3, -3).replace(/steps\.([a-z][a-z0-9-]*)/gu,
      (_, name) => `steps[${JSON.stringify(name)}]`);
    const admitted = (outcome: string | undefined, cancelled = false) => Function('steps', 'cancelled',
      `return (${expression});`)({[preparation]: {outcome}, 'earlier-independent-test': {outcome: 'failure'}},
      () => cancelled);
    assert.equal(admitted('success'), true, 'a failed sibling cannot suppress this original case');
    for (const outcome of ['failure', 'cancelled', 'skipped', undefined])
      assert.equal(admitted(outcome), false, `${row.name}: ${outcome}`);
    assert.equal(admitted('success', true), false, 'workflow cancellation remains authoritative');
    assert(steps.findIndex(item => item.id === preparation) < steps.indexOf(row), row.name);
  }
  assert.equal(jobs.host['timeout-minutes'], 60);
  assert.equal(jobs.host.strategy, undefined, 'collect serially without new shared-state concurrency');
  assert.equal(jobs.host['continue-on-error'], undefined);
});

test('manual integration keeps full core and explicit macOS opt-in', () => {
  assert.deepEqual(selectTargets(['README.md'], {event: 'push'}).targets, all);
  assert.equal(selectTargets(['README.md'], {event: 'push'}).macos, true);
  assert.deepEqual(selectTargets([], {event: 'workflow_dispatch'}).targets, all);
  assert.equal(selectTargets([], {event: 'workflow_dispatch'}).macos, false);
  assert.equal(selectTargets([], {event: 'workflow_dispatch', nativeMacos: true}).macos, true);
});
test('portable PR paths choose JS and explain deferred macOS coverage', () => {
  for (const path of ['README.md', 'src/source_span/span.mbt', 'scripts/worktree-inventory.mts']) {
    const result = validateSelection(selectTargets([path]));
    assert.deepEqual(result.targets, ['js'], path); assert.equal(result.macos, false, path);
    assert.match(result.reason, /full targets run on main integration/u);
  }
});
test('platform, per-file target, runtime ownership, identities and build retain every target', () => {
  for (const path of ['src/platform_native/sqlite/moon.pkg', 'src/platform_native/executor_slot/moon.pkg',
    'src/cmd/native_client/main.mbt', 'src/something/backend_js.mbt', 'src/a/ffi.mbt',
    'src/managed_record_runtime/read.mbt', 'src/execution_relation/rows.mbt',
    'src/connectors/local/driver.mbt', 'src/canonical_json/read.mbt', 'src/sha256/hash.mbt',
    'src/a/moon.pkg', 'packages/sdk/package.json', 'adapters/workers/package-lock.json',
    'adapters/host-node/native/api.h', 'tests/native/read.c', 'adapters/workers/runtime.wasm', 'src/a/native.c', 'src/a/memory.mbt', 'src/value_contract/cid.mbt',
    '.github/workflows/ci.yml', 'toolchain.json', 'moon.mod', 'package-lock.json',
    'spec/contracts/pin.json', 'scripts/ci-targets.mjs',
    'packages/python-sdk/src/actql_sdk/client.py', 'packages/python-local-runtime/README.md',
    'src/random/new.S', 'src/encode_core/value.mbt', 'src/decode_scalar/value.mbt', 'src/a/pkg.generated.mbti', 'portability/corpus/value.json',
    'vendor/runtime/code.mbt']) {
    const result = selectTargets([path]);
    assert.deepEqual(result.targets, all, path);
  }
});
test('unknown, unavailable, malformed and empty diff cannot omit target coverage', () => {
  for (const paths of [[], null, ['README.md', 'src/new-tool/config.json'], ['../src/a.mbt'],
    ['src/a\nb.mbt'], ['/tmp/a'], ['src//a'], ['src/a\0b']]) {
    assert.deepEqual(selectTargets(paths).targets, all, JSON.stringify(paths));
  }
  assert.equal(selectTargets(['README.md'], {failure: 'Git object unavailable'}).macos, true);
  assert.deepEqual(selectTargets(['src/a/ordinary.mbt'], {targetSensitiveDiff: true}).targets, all);
  assert.throws(() => validateSelection({schema: 'actql-ci-targets/0.1', targets: ['wasm'], macos: false, reason: 'bad'}));
  assert.throws(() => validateSelection({schema: 'actql-ci-targets/0.1', targets: ['js'], macos: undefined, reason: 'bad'}));
});
test('diff uses exact merge checkout, NUL paths, no rename hiding and no 300-file limit', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40), calls: (readonly string[])[] = [];
  const paths = [...Array.from({length: 350}, (_, i) => `docs/file-${i}.md`), 'src/platform_native/old.mbt'];
  const result = readChanges({pull_request: {base: {sha: base}}}, args => {
    calls.push(args);
    if (args[0] === 'rev-parse') return head + '\n';
    return args.includes('--name-only') ? paths.join('\0') + '\0' : '+ordinary source\n';
  });
  assert.deepEqual(result.paths, paths);
  assert.deepEqual(calls[1], ['diff', '--no-renames', '--name-only', '-z', base, head, '--']);
  assert.deepEqual(selectTargets(result.paths).targets, all);
  assert.throws(() => readChanges({}), /Missing PR base/u);
  assert.throws(() => readChanges({pull_request: {base: {sha: base}}}, () => {throw new Error('missing base');}), /missing base/u);
  assert.throws(() => readChanges({pull_request: {base: {sha: base}}}, args => args[0] === 'rev-parse' ? head : 'README.md'), /Truncated/u);
});
test('ordinary filename cannot hide target-specific syntax changes', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40);
  for (const line of ['+extern "C"', '-supported_targets = "native"', '+unsafe fn f()', '+malloc(12)', '+#cfg(target="js")', '+#borrow(value)', '+#owned(value)']) {
    const result = readChanges({pull_request: {base: {sha: base}}}, args =>
      args[0] === 'rev-parse' ? head : args.includes('--name-only') ? 'src/a/plain.mbt\0' : line);
    assert.equal(result.targetSensitiveDiff, true, line);
  }
});
test('read-only PR lifecycle, six-hour main schedule and explicit dispatch trigger CI', () => {
  assert.deepEqual(Object.keys(workflow.on).sort(), ['pull_request', 'schedule', 'workflow_dispatch']);
  assert.deepEqual(workflow.on.pull_request.types, ['opened', 'synchronize', 'reopened', 'ready_for_review', 'converted_to_draft']);
  assert.equal(workflow.on.pull_request_target, undefined);
  assert.deepEqual(workflow.on.schedule, [
    {cron: '17 6,12,18 * * *'},
    {cron: '17 0 * * 0,2-6'},
    {cron: '17 0 * * 1'},
  ]);
  assert.equal(workflow.on.workflow_run, undefined);
  assert.equal(workflow.on.merge_group, undefined);
  assert.equal(workflow.concurrency['cancel-in-progress'], "${{ !inputs.performance_matrix && github.ref != 'refs/heads/main' }}");
});
test('manual normal dispatch retains all full-family obligations, separate from probes', () => {
  const inputs = workflow.on.workflow_dispatch.inputs;
  assert.equal(inputs.performance_matrix.default, false);
  assert.equal(inputs.packed_query_evidence_probe.default, false);
  const selection = validateSelection(selectTargets([], {event: 'workflow_dispatch'}));
  assert.equal(selection.profile, 'full');
  assert.deepEqual(selection.targets, all);
  assert.equal(Object.hasOwn(selection, 'mainBaseline'), false);
  const results: Record<string, NonNullable<GateNeeds[string]>> = Object.fromEntries(gateJobs.map(name => [name, {result: 'success'}]));
  results['main-performance'] = {result: 'skipped'};
  results['health-quick'] = {result: 'skipped'};
  results['focused-tests'] = {result: 'skipped'};
  results['native-macos'] = {result: 'skipped'};
  results['python-wheels'].outputs = {'linux-x64': 'a'.repeat(40), 'darwin-arm64': 'a'.repeat(40)};
  verifyGate({sourceRevision: 'a'.repeat(40), selection}, results, {event: 'workflow_dispatch', sourceRevision: 'a'.repeat(40)});
  for (const status of ['failure', 'skipped', undefined]) {
    assert.throws(() => verifyGate({sourceRevision: 'a'.repeat(40), selection},
      {...results, core: {result: status}}, {event: 'workflow_dispatch', sourceRevision: 'a'.repeat(40)}));
  }
});
test('active main finishes while pending work coalesces and manual campaigns have separate groups', () => {
  const prefix = '${{ github.workflow }}-${{ github.ref }}-${{ ';
  assert(workflow.concurrency.group.startsWith(prefix));
  const selectGroup = workflow.concurrency.group.slice(prefix.length, -3);
  for (const [inputs, group] of [[{}, 'normal'],
    [{native_shared_remote_linux: false}, 'normal'],
    [{native_shared_remote_linux: true}, 'linux-shared-remote'],
    [{performance_matrix: true, native_shared_remote_linux: true}, 'performance'],
    [{packed_query_evidence_probe: true, native_shared_remote_linux: true}, 'evidence-probe']]) {
    assert.equal(runInNewContext(selectGroup, {inputs, github: {event_name: 'workflow_dispatch'}}, {timeout: 100}), group);
  }
  assert.equal(runInNewContext(selectGroup, {inputs: {}, github: {event_name: 'schedule'}}, {timeout: 100}), 'schedule');
  assert.equal(workflow.concurrency.queue, undefined);
  const expression = workflow.concurrency['cancel-in-progress'].slice(3, -2);
  for (const ref of ['refs/heads/main', 'refs/heads/feature']) {
    for (const performance of [false, undefined, true]) {
      assert.equal(runInNewContext(expression, {github: {ref}, inputs: {performance_matrix: performance}},
        {timeout: 100}), ref !== 'refs/heads/main' && !performance);
    }
  }
});
for (const [name, entries, producerCount, residentSeconds, remainingMinutes] of [
  ['native', 'all', 4, 900, 45],
  ['native-macos', 'all', 4, 1200, 45],
  ['native-separated-network', 'bundle', 2, 900, 25],
] as const) {
  test(`Native preparation outer budgets retain every producer and consumer window (${name})`, () => {
    const job = jobs[name + '-workloads'] ?? jobs[name];
    assert.equal(job['runs-on'], name === 'native-macos' ? 'macos-15' : 'ubuntu-24.04');
    const preparation = job.steps.find(step =>
      step.name === 'Prepare exact-source scoped Native commands and components once');
    assert.equal(preparation!.run, 'node scripts/prepare-native-runtime-bundle-fixture.mjs ' +
      '--destination "${{ runner.temp }}/native-scoped-preparation' +
      (name === 'native-separated-network' ? '-${{ matrix.profile }}' : '') + '" --entries ' + entries + ' --seconds 900' +
      (entries === 'all' ? ' --http-jobs 2' : '') +
      (residentSeconds === 900 ? '' : ' --resident-seconds ' + residentSeconds) +
      (entries === 'all' ? ' --lanes 2' : ''));
    assert.equal(preparation!.if, undefined);
    assert.equal(preparation!['continue-on-error'], undefined);
    // Only the macOS Resident cold build selects 1200 seconds; all other
    // producers retain 900 seconds. Each has its own 30-second
    // enclosing-call allowance. Keep three minutes for metadata and cleanup,
    // rounded up to a finite five-minute workflow window. This is not a
    // runtime capacity, a runtime test timeout, or a cleanup acknowledgment.
    const producerSeconds = producerCount * 900 + (entries === 'all' ? residentSeconds - 900 : 0);
    const preparationMinutes = Math.ceil((producerSeconds + producerCount * 30 + 180) / 300) * 5;
    assert.equal(preparation!['timeout-minutes'], preparationMinutes);
    assert.equal(job['timeout-minutes'], preparationMinutes + remainingMinutes,
      'the existing non-preparation window survives the outer scheduling correction');
  });
}

test('ordinary Read activation regressions run on the selected Native toolchain', () => {
  const steps = nativeWorkload('native').steps;
  const setup = steps.findIndex(step => step.uses === './.github/actions/setup-toolchain');
  const process = steps.findIndex(step => step.name ===
    'Test selected Linux x64 process-provider ABI and original physical custody');
  const index = steps.findIndex(step => step.name ===
    'Test original Read slab activation custody on selected Linux x64');
  assert.ok(setup >= 0 && setup < process && process < index);
  assert.equal(steps[index].run, 'python3 -B scripts/test_native_read_activation.py');
  assert.equal(steps[index]['timeout-minutes'], 3);
  assert.equal(steps[index].if, undefined);
  assert.equal(steps[index]['continue-on-error'], undefined);
  assert.equal(steps[index].env, undefined, 'inherit the original selected compiler and MoonBit');
  const retained = steps.find(step => step.name ===
    'Retain Linux x64 process-provider original controls');
  assert.equal(retained!.if, 'always()');
  assert.deepEqual(retained!.with.path.trim().split('\n'),
    ['_build/linux-x64-owned-process/', '_build/native-read-activation/',
      '_build/native-prepared-controls/', '_build/native-working-origin/']);
});

for (const [name, driver, output] of [
  ['prepared constructor cohorts', 'test_native_prepared_controls.py', '_build/native-prepared-controls/'],
  ['working carrier custody', 'test_native_working_origin.py', '_build/native-working-origin/'],
]) {
  test(`original ${name} execute on selected Native toolchain and retain failed diagnostics`, () => {
    const steps = nativeWorkload('native').steps;
    const setup = steps.findIndex(step => step.uses === './.github/actions/setup-toolchain');
    const read = steps.findIndex(step => step.run === 'python3 -B scripts/test_native_read_activation.py');
    const index = steps.findIndex(step => step.run === `python3 -B scripts/${driver}`);
    assert.ok(setup >= 0 && setup < read && read < index);
    assert.equal(steps[index]['timeout-minutes'], 3);
    assert.equal(steps[index].if, undefined);
    assert.equal(steps[index]['continue-on-error'], undefined);
    assert.equal(steps[index].env, undefined, 'inherit selected compiler and MoonBit');
    const retained = steps.find(step => step.name ===
      'Retain Linux x64 process-provider original controls');
    assert.equal(retained!.if, 'always()');
    assert.ok(retained!.with.path.trim().split('\n').includes(output));
  });
}

test('whole-family scheduling retains the core matrix and complete selected proof campaigns', () => {
  assert.equal(jobs['pipeline-differential']['timeout-minutes'], 60);
  assert.deepEqual(jobs.core.needs, ['select-targets', 'core-js', 'core-common', 'core-darwin']);
  assert.equal(jobs['core-common'].strategy['fail-fast'], false);
  assert.equal(jobs['core-darwin'].strategy['fail-fast'], false);
  const timeout = jobs['core-common']['timeout-minutes'];
  assert(typeof timeout === 'string');
  for (const target of ['js', 'wasm', 'native']) {
    assert.equal(runInNewContext(timeout.slice(3, -2),
      {matrix: {target}}, {timeout: 100}), target === 'native' ? 90 : 30);
  }
  assert.equal(jobs['core-common'].strategy.matrix.target, '${{ fromJSON(needs.select-targets.outputs.targets) }}');
  assert.deepEqual(jobs['native-macos-workloads'].needs, ['select-targets']);
  assert.equal(jobs['native-macos-workloads']['timeout-minutes'], 115);
  assert.equal(jobs['native-workloads']['timeout-minutes'], 110);
  assert.match(jobs['native-macos'].if, /needs\.select-targets\.outputs\.macos == 'true'/u);
  const check = jobs.check;
  for (const name of ['proof-checks', 'pipeline-differential', 'proof-mutations']) {
    assert.match(jobs[name].if, /needs\.select-targets\.outputs\.profile == 'full'/u);
    assert.deepEqual(jobs[name].needs, ['select-targets']);
  }
  const differential = jobs['pipeline-differential'].steps.map(step => step.run ?? '').join('\n');
  assert.match(differential, /node proofs\/relation-pipeline\/capacity\/run\.mjs all/u);
  assert.match(differential, /node proofs\/relation-pipeline\/run\.mjs all/u);
  // Mutation campaigns never gate a pull request or the aggregate check.
  for (const name of ['proof-mutations', 'client-distribution-mutations']) {
    assert.match(jobs[name].if, /github\.event_name != 'pull_request'/u);
    assert(!gateJobs.includes(name) && !check.needs.includes(name) && !jobs.client.needs.includes(name), name);
  }
  assert(check.needs.includes('select-targets'));
  assert.equal(check.steps.find(step => step.run?.includes('node scripts/ci-targets.mjs gate'))!.env.CI_PLAN_PATH, '${{ runner.temp }}/actql-ci-plan.json');
  assert.match(check.if, /always\(\)/u);
});
const head = 'b'.repeat(40);
const plan = (selection: Selection) => ({sourceRevision: head, selection});
const context = {event: 'pull_request', sourceRevision: head};
const results = (selection: Selection): GateNeeds => Object.fromEntries(gateJobs.map(name => [name, {
  result: gateJobRequired(selection, name) ? 'success' : 'skipped',
  ...(name === 'python-wheels' ? {outputs: Object.fromEntries(
    pythonWheelMatrix(selection).include.map(({platform}) => [platform, head]))} : {}),
}]));
const changes = (paths: readonly string[]) => paths.map(path => ({path, before: {mode: '100644', object: 'c'.repeat(40)},
  after: {mode: '100644', object: 'd'.repeat(40)}}));
const maintenanceSelection = (paths: readonly string[]) => selectTargets(paths, {maintenanceChanges: changes(paths)});

test('Native Core matrix retains Darwin profiles and adds Linux common without multiplying portable targets', t => {
  const core = jobs['core-darwin'], common = jobs['core-common'];
  const partitions = [...core.strategy.matrix.partition, ...common.strategy.matrix.partition.filter(value => value.startsWith('linux-common-'))];
  assert.deepEqual([...partitions].sort(), [...nativeCoreCiPartitions, ...nativeCoreLinuxCommonPartitions].sort());
  const selected = [{target: 'js', partition: '1/4'}].concat(all.flatMap(target => common.strategy.matrix.partition.map(partition => ({target, partition})))
    .filter(row => !common.strategy.matrix.exclude.some(excluded => excluded.target === row.target && excluded.partition === row.partition)))
    .concat(core.strategy.matrix.partition.map(partition => ({target: 'native', partition})));
  assert.deepEqual(selected.map(row => JSON.stringify(row)).sort(), [{target: 'js', partition: '1/4'}, {target: 'wasm', partition: '1/4'},
    ...nativeCoreLinuxCommonPartitions.map(partition => ({target: 'native', partition})),
    ...nativeCoreCiPartitions.map(partition => ({target: 'native', partition}))].map(row => JSON.stringify(row)).sort());
  assert.equal(core.name, "core (${{ matrix.target }}${{ matrix.target == 'native' && format(' {0}', matrix.partition) || '' }})");
  assert.equal(core.strategy['fail-fast'], false);
  assert(jobs.check.needs.includes('core'));
  assert.equal(core['continue-on-error'], undefined);
  const checks = core.steps.filter(step => step.name === 'Check common core');
  assert.equal(checks.length, 1);
  const [check] = checks;
  assert.equal(check.run, 'moon check --target "${{ matrix.target }}" --deny-warn');
  assert.equal(check.if, "${{ matrix.target != 'native' || matrix.partition == '1/2' }}");
  assert.equal(check['continue-on-error'], undefined);
  const checked = selected.filter(matrix => runInNewContext(check.if!.slice(3, -2), {matrix}));
  assert.deepEqual(checked, [{target: 'js', partition: '1/4'},
    {target: 'wasm', partition: '1/4'}, {target: 'native', partition: '1/2'}]);
  // The complete matrix above requires this Native owner. The existing final
  // gate must reject missing, failed, cancelled or skipped Core matrix work.
  const full = selectTargets(['.github/workflows/ci.yml']);
  assert(full.targets.includes('native'));
  assert.equal(gateJobRequired(full, 'core'), true);
  assert.doesNotThrow(() => verifyGate(plan(full), results(full), context));
  for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
    assert.throws(() => verifyGate(plan(full), {...results(full), core: {result}}, context));
  }
  const command = core.steps.find(step => step.name === 'Test common core');
  assert.equal(command!.env.ACTQL_TEST_NATIVE_CORE_PARTITION,
    "${{ matrix.target == 'native' && !startsWith(matrix.partition, 'linux-common-') && matrix.partition || '' }}");
  assert.equal(command!.env.ACTQL_TEST_NATIVE_CORE_SCOPED_JOBS,
    '1');
  const artifact = core.steps.find(step => step.name === 'Retain only sanitized current Native compiler diagnostics');
  assert(artifact!.with.name.includes('${{ strategy.job-index }}'));
  assert(!artifact!.with.name.includes('${{ matrix.partition }}'), 'Partition slashes are invalid artifact names');
  const f = nativeCoreCommandPort(t, command!.run!);
  for (const partition of partitions) for (const status of [0, 7]) {
    const {result, calls} = f.run(partition, {clock: status, ordinary: status});
    assert.equal(result.error, undefined); assert.equal(result.signal, null);
    assert.equal(result.status, status, result.stderr);
    if (partition.startsWith('linux-common-')) {
      assert.equal(calls.length, 1);
      assert.equal(calls[0].entry, 'scripts/test-native-core-linux-common.mjs');
      assert.equal(calls[0].args[0], partition); assert.equal(calls[0].backend, '0');
      continue;
    }
    assert.equal(calls[0].phase, 'clock'); assert.equal(calls[0].partition, '');
    assert(calls[0].args.includes('platform_native/trusted_clock'));
    const profiles = calls.filter(call => call.phase === 'profile');
    assert.deepEqual(profiles.map(call => call.partition), status ? [] :
      partition === '1/2' ? [partition, 'source'] : [partition]);
    for (const call of profiles) {
      assert.equal(call.entry, 'scripts/test-native-core.mjs'); assert.equal(call.backend, '0');
      for (const flag of ['--deny-warn', '--release', '--strip', '--no-parallelize']) assert(call.args.includes(flag));
      assert.equal(Number(call.args[call.args.indexOf('-j') + 1]), 2);
      assert(!call.args.some((arg: string) => /^(?:--filter|--index|--test-name-pattern)(?:=|$)/u.test(arg)));
    }
  }
});


// Execute the actual YAML recipe with its public partition module. Only the
// compiler entrances are command ports; no test/runtime compiler is started.
function nativeCoreCommandPort(t: TestContext, command: string) {
  const root = mkdtempSync(join(tmpdir(), 'actql-native-partition-workflow-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  mkdirSync(join(root, 'scripts'));
  writeFileSync(join(root, 'scripts/ci-core-partitions.mjs'),
    readFileSync(new URL('./ci-core-partitions.mjs', import.meta.url)));
  const log = join(root, 'commands.jsonl');
  writeFileSync(join(root, 'node'), '#!' + process.execPath + '\n' + `
    const {appendFileSync}=require('node:fs'),{spawnSync}=require('node:child_process');
    const args=process.argv.slice(2),entry=args.shift();
    if(entry==='--input-type=module') {
      const result=spawnSync(process.execPath,[entry,...args],{stdio:'inherit',env:process.env});
      process.exit(result.status??1);
    }
    const phase=entry==='scripts/test-native-core-linux-common.mjs'?'linux':args.includes('--release')?'profile':'clock';
    const partition=process.env.ACTQL_TEST_NATIVE_CORE_PARTITION??'';
    appendFileSync(${JSON.stringify(log)},JSON.stringify({entry,args,phase,partition,pid:process.pid,
      backend:process.env.MOONBIT_NEW_NATIVE,cache:process.env.ACTQL_TEST_NATIVE_CORE_CCACHE,
      cacheDirectory:process.env.ACTQL_TEST_NATIVE_CORE_CCACHE_DIR})+'\\n');
    if(phase==='profile'&&partition!=='source'&&process.env.ACTQL_FIXTURE_SIGNAL==='ordinary')process.kill(process.pid,'SIGTERM');
    else process.exit(Number(process.env[phase==='clock'?'ACTQL_FIXTURE_CLOCK_EXIT':
      partition==='source'?'ACTQL_FIXTURE_SOURCE_EXIT':'ACTQL_FIXTURE_ORDINARY_EXIT']??0));
  `);
  chmodSync(join(root, 'node'), 0o755);
  return {run(partition: string, {clock = 0, ordinary = 0, source = 0, signal = '', readonlyCache = false, hostedPlan = false} = {}) {
    writeFileSync(log, '');
    const run = command.replaceAll('${{ matrix.target }}', 'native')
      .replaceAll('${{ matrix.partition }}', partition);
    const result = spawnSync('bash', ['-eo', 'pipefail', '-c',
      (readonlyCache ? 'readonly ACTQL_TEST_NATIVE_CORE_CCACHE\n' : '') + run], {cwd: root,
      encoding: 'utf8', timeout: 5000, env: {...process.env,
        PATH: root + ':' + process.env.PATH, CI_PLAN: '',
        CI_PLAN_PATH: hostedPlan ? join(root, 'original-hosted-plan.json') : '',
        ACTQL_TEST_NATIVE_CORE_PARTITION: partition.startsWith('linux-common-') ? '' : partition,
        ACTQL_TEST_NATIVE_CORE_CCACHE: '/explicit-original-cache',
        ACTQL_TEST_NATIVE_CORE_CCACHE_DIR: '/explicit-original-cache-directory',
        ACTQL_FIXTURE_CLOCK_EXIT: String(clock), ACTQL_FIXTURE_ORDINARY_EXIT: String(ordinary),
        ACTQL_FIXTURE_SOURCE_EXIT: String(source), ACTQL_FIXTURE_SIGNAL: signal}});
    return {result, calls: readFileSync(log, 'utf8').split('\n').filter(Boolean).map(line => JSON.parse(line))};
  }};
}

test('Darwin Source co-location retains independent failures and its original non-cache child', t => {
  const command = jobs['core-darwin'].steps.find(step => step.name === 'Test common core');
  const f = nativeCoreCommandPort(t, command!.run!);
  for (const ordinary of [0, 7]) {
    const local = f.run('', {ordinary});
    assert.equal(local.result.status, ordinary, local.result.stderr);
    assert.deepEqual(local.calls.map(call => [call.phase, call.partition]),
      [['clock', ''], ['profile', '']], 'local Core keeps one complete original invocation');
  }
  const missingHostedPartition = f.run('', {hostedPlan: true});
  assert.notEqual(missingHostedPartition.result.status, 0);
  assert.match(missingHostedPartition.result.stderr, /Unknown hosted Native Core partition/u);
  assert.equal(missingHostedPartition.calls.filter(call => call.phase === 'profile').length, 0);
  for (const [ordinary, source] of [[0, 0], [7, 0], [0, 9], [7, 9]]) {
    const {result, calls} = f.run('1/2', {ordinary, source});
    assert.ifError(result.error); assert.equal(result.signal, null);
    assert.equal(result.status, ordinary || source, result.stderr);
    const selected = calls.filter(call => call.phase === 'profile');
    assert.deepEqual(selected.map(call => call.partition), ['1/2', 'source']);
    assert.notEqual(selected[0].pid, selected[1].pid, 'each original entrance is a fresh process');
    assert.equal(selected[0].cache, '/explicit-original-cache');
    assert.equal(selected[0].cacheDirectory, '/explicit-original-cache-directory');
    assert.equal(selected[1].cache, undefined); assert.equal(selected[1].cacheDirectory, undefined);
  }
  const stopped = f.run('1/2', {signal: 'ordinary'});
  assert.equal(stopped.result.status, 143, stopped.result.stderr);
  assert.deepEqual(stopped.calls.filter(call => call.phase === 'profile').map(call => call.partition), ['1/2']);
  const retainedCache = f.run('1/2', {readonlyCache: true});
  assert.notEqual(retainedCache.result.status, 0, 'cannot select Source if cache isolation failed');
  assert.deepEqual(retainedCache.calls.filter(call => call.phase === 'profile').map(call => call.partition), ['1/2']);
  const invalid = f.run('foreign');
  assert.notEqual(invalid.result.status, 0);
  assert.match(invalid.result.stderr, /Unknown hosted Native Core partition/u);
  assert.equal(invalid.calls.filter(call => call.phase === 'profile').length, 0);
});

test('required aggregate rejects failed, cancelled, skipped and missing selected jobs', () => {
  const selection = selectTargets(['src/unregistered/engine.mbt']);
  assert.equal(verifyGate(plan(selection), results(selection), context).length, gateJobs.length);
  for (const name of gateJobs.filter(name => gateJobRequired(selection, name))) {
    for (const result of ['failure', 'cancelled', 'skipped', 'in_progress', undefined]) {
      const candidate = results(selection); candidate[name] = {result};
      assert.throws(() => verifyGate(plan(selection), candidate, context), `${name}: ${result}`);
    }
    const candidate = results(selection); delete candidate[name];
    assert.throws(() => verifyGate(plan(selection), candidate, context), /dependency inventory/u);
  }
  assert.throws(() => verifyGate(plan(selection), {...results(selection), unknown: {result: 'success'}}, context));
  const portable = selectTargets(['README.md']);
  assert.doesNotThrow(() => verifyGate(plan(portable), results(portable), context));
  assert.throws(() => verifyGate(plan(selection), results(portable), context));
});

// The unchanged annotation can be far outside the edited hunk.
test('whole source versions retain target and ownership annotation context', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40);
  const result = readChanges({pull_request: {base: {sha: base}}}, args =>
    args[0] === 'rev-parse' ? head : args[0] === 'show' ? '#cfg(target="js")\nfn f() { 2 }' :
      args.includes('--name-only') ? 'src/a/plain.mbt\0' : '+ 2');
  assert.equal(result.targetSensitiveDiff, true);
  const added = readChanges({pull_request: {base: {sha: base}}}, args => {
    if (args[0] === 'show') throw new Error('new source has no base object');
    return args[0] === 'rev-parse' ? head : args.includes('--name-only') ? 'src/a/new.mbt\0' : '+ 2';
  });
  assert.equal(added.targetSensitiveDiff, true);
});

test('canonical identities in otherwise portable source files retain all targets', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40);
  for (const token of ['law_cid', '@sha256.hash(text)', 'canonical_value', 'preimage', 'hash_value']) {
    const result = readChanges({pull_request: {base: {sha: base}}}, args =>
      args[0] === 'rev-parse' ? head : args[0] === 'show' ? token :
        args.includes('--name-only') ? 'src/graph_contract/contract.mbt\0' : '+ordinary edit');
    assert.equal(result.targetSensitiveDiff, true, token);
    assert.deepEqual(selectTargets(result.paths, result).targets, all, token);
  }
});

test('P1: unregistered Core source cannot qualify by directory; other runtime files keep their own jobs', () => {
  const source = selectTargets(['src/source_frontend/lower.mbt'], {targetSensitiveDiff: false});
  assert.deepEqual(source.targets, all);
  for (const path of ['adapters/new-engine/index.mjs', 'adapters/workers/wrangler.toml', 'packages/sdk/tsconfig.json']) {
    const selected = validateSelection(selectTargets([path], {targetSensitiveDiff: false}));
    assert.deepEqual(selected.targets, ['js'], path);
    for (const name of ['core', 'host', 'client', 'workers', 'native'])
      assert.equal(gateJobRequired(selected, name), true, `${path}/${name}`);
  }
});
test('an existing unregistered MoonBit file stays full even with portable contents', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40);
  const result = readChanges({pull_request: {base: {sha: base}}}, args =>
    args[0] === 'rev-parse' ? head : args[0] === 'show' ? 'fn add(a: Int, b: Int) -> Int { a + b }' :
      args.includes('--name-only') ? 'src/unregistered/arithmetic.mbt\0' : '+ a + b');
  assert.equal(result.targetSensitiveDiff, false);
  assert.deepEqual(selectTargets(result.paths, result).targets, all);
  assert.equal(gateJobRequired(selectTargets(result.paths, result), 'core'), true);
});
test('only the exact registered portable source file qualifies, not siblings or configuration', () => {
  assert.deepEqual(selectTargets(['src/source_span/span.mbt']).targets, ['js']);
  for (const path of ['src/source_span/other.mbt', 'src/source_span/moon.pkg']) {
    assert.deepEqual(selectTargets([path]).targets, all, path);
  }
  assert.deepEqual(selectTargets(['src/source_span/span.mbt'], {targetSensitiveDiff: true}).targets, all);
});

test('registered files cannot hide type/mode changes or head-only target annotations', () => {
  const base = 'a'.repeat(40), head = 'b'.repeat(40), path = 'src/source_span/span.mbt';
  const calls: string[] = [];
  const result = readChanges({pull_request: {base: {sha: base}}}, args => {
    if (args[0] === 'rev-parse') return head;
    if (args[0] === 'show') {
      calls.push(args[1]);
      return args[1].startsWith(base) ? 'pub struct Span { line : Int }' : '#cfg(target="js")\npub struct Span { line : Int }';
    }
    return args.includes('--name-only') ? path + '\0' : '+ line : Int';
  });
  assert.equal(result.targetSensitiveDiff, true);
  assert.deepEqual(calls, [`${base}:${path}`, `${head}:${path}`]);
  for (const header of ['old mode 100644\nnew mode 120000', 'new file mode 100644', 'deleted file mode 100644']) {
    const changed = readChanges({pull_request: {base: {sha: base}}}, args =>
      args[0] === 'rev-parse' ? head : args[0] === 'show' ? 'pub struct Span { line : Int }' :
        args.includes('--name-only') ? path + '\0' : header + '\n+ other-path');
    assert.equal(changed.targetSensitiveDiff, true, header);
    assert.deepEqual(selectTargets(changed.paths, changed).targets, all);
  }
});

test('CI selection follows the owned contract baseline without a legacy exception', () => {
  for (const path of ['README.md', 'src/unregistered/engine.mbt']) {
    assert.equal(validateSelection(selectTargets([path])).schema, 'actql-ci-targets/0.1');
  }
  const previous = ['actql-ci-targets', '1'].join('/');
  assert.throws(() => validateSelection({...selectTargets(['README.md']), schema: previous}));
  for (const file of ['ci-targets.mts', 'ci-targets.test.mts']) {
    assert.deepEqual(occurrences(readFileSync(new URL(file, import.meta.url), 'utf8'), `scripts/${file}`), []);
  }
});


test('reviewed evaluation test modifications retain the existing light gate', () => {
  const paths = ['examples/infer-evaluation/evaluate.test.mjs',
    'examples/infer-evaluation/compare-source-instructions.test.mjs'];
  for (const path of paths) {
    assert(readFileSync(new URL('../' + path, import.meta.url), 'utf8').includes('test('));
    const value = validateSelection(maintenanceSelection([path]));
    assert.equal(value.profile, 'maintenance', path);
    assert.equal(deepProofRequired(value), false);
    assert.equal(verifyGate(plan(value), results(value), context).length, gateJobs.length);
  }
  assert.equal(maintenanceSelection([...paths, 'docs/development.md']).profile, 'maintenance');
  for (const input of ['examples/infer-evaluation/evaluate.mjs',
    'examples/infer-evaluation/compare-source-instructions.mjs',
    'examples/infer-evaluation/evidence-reference.mjs',
    'packages/sdk/host-port.mjs', 'src/client_local_host/moon.pkg',
    'package.json', 'toolchain.json', '.github/workflows/ci.yml',
    'proofs/relation-pipeline/inventory.mts', 'examples/infer-evaluation/new.test.mjs']) {
    const value = maintenanceSelection([paths[0], input]);
    assert.equal(value.profile, 'full', input);
    // Only an input of the differential workspace selects that campaign.
    assert.equal(deepProofRequired(value), ['src/client_local_host/moon.pkg', 'package.json', 'toolchain.json',
      '.github/workflows/ci.yml', 'proofs/relation-pipeline/inventory.mts'].includes(input), input);
  }
});

test('actual evaluation Source Git changes reject additions deletions renames and shared inputs', t => {
  const checkout = mkdtempSync(join(tmpdir(), 'actql-ci-evaluation-'));
  t.after(() => rmSync(checkout, {recursive: true, force: true}));
  const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !name.startsWith('GIT_')));
  Object.assign(env, {GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null'});
  const git = (args: readonly string[]) => {
    const result = spawnSync('git', args, {cwd: checkout, env, encoding: 'utf8'});
    assert.equal(result.status, 0, result.stderr); return result.stdout;
  };
  const reviewed = ['examples/infer-evaluation/evaluate.test.mjs',
    'examples/infer-evaluation/compare-source-instructions.test.mjs'];
  const shared = ['examples/infer-evaluation/evaluate.mjs', 'packages/sdk/host-port.mjs',
    'src/client_local_host/source_capture.mbt', 'package.json', 'toolchain.json',
    '.github/workflows/ci.yml', 'proofs/relation-pipeline/inventory.mts'];
  for (const file of [...reviewed, ...shared, 'docs/development.md']) {
    const target = join(checkout, file); mkdirSync(dirname(target), {recursive: true});
    writeFileSync(target, readFileSync(new URL('../' + file, import.meta.url)));
  }
  git(['init', '--quiet']); git(['config', 'user.name', 'Evaluation Source Fixture']);
  git(['config', 'user.email', 'evaluation@example.invalid']); git(['config', 'commit.gpgsign', 'false']);
  git(['config', 'core.filemode', 'true']); git(['add', '.']); git(['commit', '--quiet', '-m', 'Actual original Source inputs']);
  const base = git(['rev-parse', 'HEAD']).trim();
  const edit = (file: string) => writeFileSync(join(checkout, file), readFileSync(join(checkout, file), 'utf8') + '\n');
  const inspect = (before = base) => {
    git(['add', '--all']); git(['commit', '--quiet', '-m', 'Independent fixture change']);
    const read = readChanges({pull_request: {base: {sha: before}}}, git);
    return validateSelection(selectTargets(read.paths, read));
  };
  for (const file of reviewed) {
    git(['reset', '--hard', base]); edit(file);
    const value = inspect(); assert.equal(value.profile, 'maintenance', file);
    const revision = git(['rev-parse', 'HEAD']).trim();
    const envelope = {sourceRevision: revision, selection: value};
    assert.equal(verifyGate(envelope, results(value), {event: 'pull_request', sourceRevision: revision}).length, gateJobs.length);
  }
  git(['reset', '--hard', base]);
  for (const file of [...reviewed, 'docs/development.md']) edit(file);
  assert.equal(inspect().profile, 'maintenance', 'known independent regions keep the same required union');
  for (const file of shared) {
    git(['reset', '--hard', base]); edit(reviewed[0]); edit(file);
    assert.equal(inspect().profile, 'full', file);
  }
  git(['reset', '--hard', base]); git(['rm', reviewed[0]]); assert.equal(inspect().profile, 'full');
  git(['reset', '--hard', base]); git(['rm', reviewed[1]]); git(['mv', reviewed[0], reviewed[1]]);
  assert.equal(inspect().profile, 'full', 'a rename between two reviewed names still exposes the deletion');
  git(['reset', '--hard', base]); chmodSync(join(checkout, reviewed[0]), 0o755);
  assert.equal(inspect().profile, 'full');
  git(['reset', '--hard', base]); git(['rm', reviewed[0]]); git(['commit', '--quiet', '-m', 'Absent reviewed file']);
  const absent = git(['rev-parse', 'HEAD']).trim();
  writeFileSync(join(checkout, reviewed[0]), readFileSync(new URL('../' + reviewed[0], import.meta.url)));
  assert.equal(inspect(absent).profile, 'full', 'a reviewed pathname is not permission for a new file');
});

test('Native command parsing remains a full execution input when its implementation changes alone', () => {
  const path = 'scripts/verification-actions.mts';
  for (const caller of ['native-core-test-selection.mjs', 'native-core-scoped-profile.mjs']) {
    const source = readFileSync(new URL(caller, import.meta.url), 'utf8');
    const module = parseModule(source, {ecmaVersion: 'latest', sourceType: 'module'});
    assert(module.body.some(statement => statement.type === 'ImportDeclaration'
      && statement.source.value === './verification-actions.mjs'
      && statement.specifiers.some(binding => binding.type === 'ImportSpecifier'
        && binding.imported.type === 'Identifier' && binding.imported.name === 'parseCommands' && binding.local.name === 'parseCommands')), caller);
  }
  const selection = maintenanceSelection([path]);
  assert.equal(selection.profile, 'full');
  assert.deepEqual(selection.targets, ['js', 'wasm', 'native']);
  assert.equal(selection.macos, true);
  // The parser is not an input of the differential workspace.
  assert.equal(deepProofRequired(selection), false);
  assert(!maintenanceFiles.includes(path));
  for (const job of ['core', 'native', 'native-macos', 'host', 'client', 'proof-checks'])
    assert.equal(gateJobRequired(selection, job), true, job);
  assert.throws(() => verifyGate(plan(selection), {...results(selection), core: {result: 'skipped'}}, context));
  assert.equal(maintenanceSelection(['scripts/verification-actions.test.mts']).profile, 'maintenance');
});

test('maintenance inventory is nonempty unique and every existing reviewed modification qualifies', () => {
  assert(maintenanceFiles.length > 0);
  assert.equal(new Set(maintenanceFiles).size, maintenanceFiles.length);
  for (const path of maintenanceFiles) {
    const selection = validateSelection(maintenanceSelection([path]));
    assert.equal(selection.profile, documentationFiles.includes(path) ? 'documentation' : 'maintenance', path);
    const lines = verifyGate(plan(selection), results(selection), context);
    assert(lines.some(line => line.startsWith('NOT APPLICABLE pipeline-differential')));
    assert(lines.some(line => line.startsWith('PASS lint')));
    assert(lines.some(line => line.startsWith('PASS spec')));
  }
  assert.equal(maintenanceSelection(maintenanceFiles).profile, 'maintenance');
  for (const path of ['README.md', 'src/source_span/span.mbt', 'packages/sdk/README.md',
    'docs/spec/language.md', 'docs/design/something.md', 'docs/reviews/report.json',
    'scripts/local-checks.mjs',
    'scripts/ci-review.config.json', 'scripts/new-reporter.mjs',
    'scripts/ci-artifact-reader.mjs', 'scripts/ci-artifact-reader.test.mjs',
    'scripts/verification-actions.mjs', 'scripts/verification-actions.mts']) {
    assert.equal(maintenanceSelection([path]).profile, 'full', path);
    assert.equal(maintenanceSelection([maintenanceFiles[0], path]).profile, 'full', path);
  }
  // Proof tooling has its own profile and does not combine with this inventory.
  assert.equal(maintenanceSelection(['proofs/relation-pipeline/run.mjs']).profile, 'tooling');
  assert.equal(maintenanceSelection([maintenanceFiles[0], 'proofs/relation-pipeline/run.mjs']).profile, 'full');
  assert.equal(selectTargets(maintenanceFiles).profile, 'full', 'paths alone are not modification evidence');
});

test('documentation modifications select the same mandatory lightweight jobs on PR and main push', () => {
  for (const event of ['pull_request', 'push']) for (const paths of [[...documentationFiles], ...documentationFiles.map(path => [path])]) {
    const selection = validateSelection(selectTargets(paths, {event, maintenanceChanges: changes(paths)}));
    assert.equal(selection.profile, 'documentation');
    assert.equal(deepProofRequired(selection), false);
    assert.equal(pythonWheelAcceptanceRequired(selection), false);
    for (const name of gateJobs) assert.equal(gateJobRequired(selection, name),
      ['select-targets', 'preflight', 'lint', 'spec'].includes(name), name);
    const env = {...context, event};
    verifyGate(plan(selection), results(selection), env);
    for (const name of ['select-targets', 'preflight', 'lint', 'spec']) for (const result of ['failure', 'cancelled', 'skipped', undefined])
      assert.throws(() => verifyGate(plan(selection), {...results(selection), [name]: {result}}, env), new RegExp(name));
    for (const mutate of [
      value => {value.event = 'schedule';}, value => {value.event = 'workflow_dispatch';},
      value => {value.paths.push('docs/spec/language.md');},
      value => {value.maintenanceChanges![0].before.mode = '120000';},
      value => {value.maintenanceChanges![0].after.mode = '100755';},
      value => {value.maintenanceChanges![0].before.object = '0'.repeat(40);},
      value => {value.maintenanceChanges![0].after.object = value.maintenanceChanges![0].before.object;},
    ] satisfies ((value: SelectionMutation) => void)[]) {
      const changed = structuredClone(selection); mutate(changed);
      assert.throws(() => validateSelection(changed));
    }
  }
  const paths = ['docs/reference/status.md'];
  for (const event of ['schedule', 'workflow_dispatch'])
    assert.equal(selectTargets(paths, {event, maintenanceChanges: changes(paths)}).profile, 'full');
  assert.equal(selectTargets(paths, {draft: true, maintenanceChanges: changes(paths)}).profile, 'draft');
  for (const event of ['pull_request', 'push']) {
    assert.equal(selectTargets(paths, {event}).profile, 'full', 'a pathname alone is insufficient');
    assert.equal(selectTargets(paths, {event, failure: 'Missing Git endpoint', maintenanceChanges: changes(paths)}).profile, 'full');
    for (const other of ['docs/spec/language.md', 'docs/design/versioning.md', 'docs/reference/check-reasons.md',
      'docs/getting-started/quickstart.md', 'docs/development.md', 'README.md',
      'docs/guides/unreviewed.md', 'spec/contracts/example.json', 'src/source_span/span.mbt', 'package.json']) {
      const mixed = [...paths, other];
      assert.equal(selectTargets(mixed, {event, maintenanceChanges: changes(mixed)}).profile, 'full', other);
    }
  }
});

test('real Git endpoints admit only existing regular documentation modifications for both events', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-docs-endpoints-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const git = (args: readonly string[]) => {
    const result = spawnSync('git', args, {cwd: root, encoding: 'utf8', timeout: 5000});
    assert.equal(result.error, undefined); assert.equal(result.status, 0, result.stderr);
    return result.stdout;
  };
  git(['init', '--quiet']); git(['config', 'user.name', 'Fixture']); git(['config', 'user.email', 'fixture@example.invalid']);
  const path = 'docs/reference/status.md'; mkdirSync(dirname(join(root, path)), {recursive: true});
  writeFileSync(join(root, path), '# Original status\n');
  writeFileSync(join(root, 'package.json'), JSON.stringify({version: '0.0.1'}));
  git(['add', '.']); git(['-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'Original documentation']);
  const before = git(['rev-parse', 'HEAD']).trim();
  const inspect = (event: string) => {
    const after = git(['rev-parse', 'HEAD']).trim();
    const read = event === 'push' ? readPushChanges({ref: 'refs/heads/main', before, after}, after, git)
      : readChanges({pull_request: {base: {sha: before}}}, git);
    return selectTargets(read.paths, {...read, event});
  };
  const commit = () => {git(['add', '-A']); git(['-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'Changed documentation']);};
  const reset = () => git(['reset', '--hard', before]);
  writeFileSync(join(root, path), '# Updated status\nRun and cleanup are documented, not executed.\n'); commit();
  for (const event of ['pull_request', 'push']) {
    assert.equal(inspect(event).profile, 'documentation');
    const after = git(['rev-parse', 'HEAD']).trim();
    const payload = event === 'push' ? {ref: 'refs/heads/main', before, after}
      : {action: 'synchronize', pull_request: {draft: false, base: {sha: before}}};
    const eventFile = join(root, 'event.json'), output = join(root, 'output.txt');
    writeFileSync(eventFile, JSON.stringify(payload));
    for (const command of ['documentation-candidate', null]) {
      writeFileSync(output, '');
      const result = spawnSync(process.execPath, [fileURLToPath(new URL('./ci-targets.mjs', import.meta.url)), ...(command ? [command] : [])], {
        cwd: root, encoding: 'utf8', timeout: 10000,
        env: {...process.env, GITHUB_EVENT_NAME: event, GITHUB_EVENT_PATH: eventFile, GITHUB_SHA: after,
          GITHUB_REF: event === 'push' ? 'refs/heads/main' : 'refs/pull/1/merge', GITHUB_OUTPUT: output, GITHUB_STEP_SUMMARY: ''},
      });
      assert.equal(result.error, undefined); assert.equal(result.status, 0, result.stderr);
      const published = readFileSync(output, 'utf8');
      if (command) assert.equal(published, 'required=true\n');
      else {
        const envelope = JSON.parse(published.split('\n').find(line => line.startsWith('plan='))!.slice(5));
        assert.equal(envelope.sourceRevision, after); assert.equal(envelope.selection.profile, 'documentation');
        assert(published.includes('deep_proofs=false\n')); assert(published.includes('python_wheels=false\n'));
      }
    }
  }
  // Event/command outputs are not fixture Source inputs for the next commit.
  rmSync(join(root, 'event.json')); rmSync(join(root, 'output.txt'));
  for (const edit of [
    () => {chmodSync(join(root, path), 0o755);},
    () => {git(['rm', path]);},
    () => {git(['mv', path, 'CONTRIBUTING.md']);},
    () => {git(['rm', path]); mkdirSync(dirname(join(root, path)), {recursive: true}); symlinkSync('../../target', join(root, path));},
    () => {writeFileSync(join(root, 'CONTRIBUTING.md'), '# Newly added reviewed filename\n');},
    () => {writeFileSync(join(root, 'product.mbt'), 'new runtime input\n');},
  ]) {
    reset(); edit(); commit();
    for (const event of ['pull_request', 'push']) assert.equal(inspect(event).profile, 'full');
  }
});

test('documentation keeps required job names and real document checks without compiler or product fan-out', () => {
  for (const event of ['pull_request', 'push']) {
    const paths = ['docs/reference/status.md'];
    const selection = selectTargets(paths, {event, maintenanceChanges: changes(paths)});
    const needs: Record<string, NonNullable<GateNeeds[string]>> = Object.fromEntries(Object.keys(jobs).map(name => [name, {result: 'skipped'}]));
    needs['select-targets'] = {result: 'success', outputs: {profile: selection.profile, targets: JSON.stringify(selection.targets),
      macos: 'false', deep_proofs: 'false', python_wheels: 'false'}};
    for (const [name, job] of Object.entries(jobs)) {
      const expression = job.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
        .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, key) => `needs[${JSON.stringify(key)}]`);
      const enabled = runInNewContext(expression, {needs, inputs: {}, vars: {},
        always: () => true, cancelled: () => false, toJSON: JSON.stringify, fromJSON: JSON.parse,
        contains: (items: readonly unknown[], item: unknown) => items.includes(item),
        github: {event_name: event, ref: 'refs/heads/main', event: {repository: {visibility: 'public', private: false}, pull_request: {draft: false}}},
      }, {timeout: 100});
      assert.equal(enabled, ['select-targets', 'preflight', 'lint', 'spec', 'check'].includes(name), `${event}/${name}`);
    }
  }
  const enabled = (name: string) => jobs[name].steps.filter(step => draftStepEnabled(step, 'documentation'));
  for (const name of ['preflight', 'lint', 'spec']) {
    const steps = enabled(name);
    assert(!steps.some(step => /setup-toolchain|setup-python/u.test(step.uses ?? '') || /\bmoon\b|setup-moonbit|check-moonbit-api/u.test(step.run ?? '')), name);
    assert(steps.some(step => step.uses?.startsWith('actions/setup-node@')));
    assert(steps.some(step => step.run === 'npm ci'));
    assert(!steps.some(step => step['continue-on-error']));
  }
  assert(enabled('preflight').some(step => step.run === 'npm run check:metadata'));
  assert(enabled('preflight').some(step => step.run === 'node scripts/ci-preflight.mjs'));
  const lint = enabled('lint').filter(step => step.run && step.run !== 'npm ci');
  assert(lint.some(step => step.run!.includes('scripts/document-validation.test.mjs')));
  for (const step of lint) {
    assert(step.run!.startsWith('node scripts/local-checks.mjs test node '));
    assert(step.run!.includes('--timeout-seconds')); assert(step.run!.includes('--kill-grace-seconds'));
    assert(!step.run!.includes('continue-on-error'));
  }
  for (const recipe of ['check:links', 'check:examples'])
    assert(enabled('spec').some(step => step.run === `npm run ${recipe}`));
});

test('raw Git classification rejects additions deletions renames modes and malformed inventories', () => {
  const path = 'scripts/worktree-inventory.mts', base = 'a'.repeat(40);
  const raw = (status = 'M', before = '100644', after = '100644') =>
    `:${before} ${after} ${'c'.repeat(40)} ${'d'.repeat(40)} ${status}\0${path}\0`;
  const inspect = (output: string) => readChanges({pull_request: {base: {sha: base}}}, args =>
    args[0] === 'rev-parse' ? head : args.includes('--name-only') ? path + '\0' :
      args.includes('--raw') ? output : '+report hash and target text');
  const modified = inspect(raw());
  assert.equal(modified.targetSensitiveDiff, true, 'report terminology still triggers existing target scanner');
  assert.equal(selectTargets(modified.paths, modified).profile, 'maintenance');
  for (const output of [raw('A', '000000'), raw('D', '100644', '000000'), raw('R100'),
    raw('T', '100644', '120000'), raw('M', '100644', '100755'), raw('M', '120000', '120000')]) {
    const changed = inspect(output);
    assert.equal(selectTargets(changed.paths, changed).profile, 'full');
    // An ordinary script is outside the Core target inputs in every shape.
    assert.deepEqual(selectTargets(changed.paths, changed).targets, ['js']);
  }
  for (const output of ['', raw().slice(0, -1), raw() + raw(), raw().replace(path, 'scripts/other.mjs'), 'malformed\0']) {
    assert.throws(() => inspect(output));
  }
});

test('maintenance plans reject inconsistent fields identities and input membership', () => {
  const selection = maintenanceSelection(['docs/development.md']);
  for (const mutate of [
    value => { value.profile = 'unknown'; }, value => { value.event = 'push'; },
    value => { value.macos = true; }, value => { value.targets = all; },
    value => { value.paths.push('unknown'); }, value => { value.paths.push(value.paths[0]); },
    value => { value.maintenanceChanges = null; }, value => { value.maintenanceChanges![0].path = 'unknown'; },
    value => { value.maintenanceChanges![0].before.mode = '120000'; },
    value => { value.maintenanceChanges![0].after.object = value.maintenanceChanges![0].before.object; },
    value => { value.maintenanceChanges![0].before.object = 'bad'; },
    value => { value.maintenanceChanges![0].before.object = '0'.repeat(40); },
    value => { Object.assign(value.maintenanceChanges![0], {status: 'M'}); }, value => { value.extra = true; },
    value => { delete value.profile; }, value => { value.reason = ''; },
  ] satisfies ((value: SelectionMutation) => void)[]) {
    const invalid = structuredClone(selection); mutate(invalid);
    assert.throws(() => validateSelection(invalid));
  }
  assert.throws(() => verifyGate({...plan(selection), sourceRevision: 'a'.repeat(40)}, results(selection), context));
  assert.throws(() => verifyGate(plan(selection), results(selection), {...context, event: 'push'}));
  assert.throws(() => verifyGate({...plan(selection), ...{extra: true}}, results(selection), context));
  for (const event of ['push', 'workflow_dispatch', 'merge_group']) {
    const value = selectTargets(maintenanceFiles, {event, maintenanceChanges: changes(maintenanceFiles)});
    assert.equal(value.profile, 'full'); assert.deepEqual(value.targets, all);
    assert.throws(() => validateSelection({...value, targets: ['js']}));
    if (event !== 'workflow_dispatch') assert.throws(() => validateSelection({...value, macos: false}));
  }
});

test('maintenance N/A is explicit and cannot hide execution or selected check failures', () => {
  const selection = maintenanceSelection(['docs/development.md']);
  for (const name of gateJobs) {
    const candidate = results(selection);
    candidate[name] = {result: candidate[name]!.result === 'success' ? 'skipped' : 'success'};
    assert.throws(() => verifyGate(plan(selection), candidate, context), name);
    for (const result of ['failure', 'cancelled', undefined]) {
      candidate[name] = {result};
      assert.throws(() => verifyGate(plan(selection), candidate, context), name);
    }
  }
});

// Exercise the real GitHub job expressions, including always() behavior.
const scheduled = (name: string, needs: GateNeeds, inputs = {}, isCancelled = false) => {
  const expression = jobs[name].if.slice(3, -3).replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  return Function('needs', 'inputs', 'always', 'cancelled', 'vars', 'github', 'toJSON', 'fromJSON', 'contains', `return (${expression});`)(needs, inputs, () => true, () => isCancelled,
    {}, {event: {repository: {visibility: 'public', private: false}}}, JSON.stringify, JSON.parse, (values: readonly unknown[], value: unknown) => values.includes(value));
};
const pythonWheelWorkflowNeeds = (selection: Selection, version = '0.0.1') => {
  const matrix = pythonWheelMatrix(selection, version);
  const preparationOnly = pythonWheelPreparationOnly(selection, version);
  const paired = version === '0.0.3' && !preparationOnly && matrix.include.length === 2;
  return {
    'select-targets': {result: 'success', outputs: {
      profile: selection.profile, targets: JSON.stringify(selection.targets), macos: String(selection.macos),
      python_wheels: String(matrix.include.length > 0), python_wheel_matrix: JSON.stringify(matrix),
      python_wheel_pair: String(paired), python_runtime_only: String(preparationOnly),
    }},
    'python-runtime-preparation': {result: paired ? 'success' : 'skipped'},
    'python-shared-wheels': {result: paired ? 'success' : 'skipped'},
  };
};

test('versioned Python jobs require the same successful producer chain', () => {
  const ready = pythonWheelWorkflowNeeds(selectTargets([], {event: 'push'}), '0.0.3');
  const draft = pythonWheelWorkflowNeeds(selectTargets(['package.json'], {draft: true}), '0.0.3');
  const old = pythonWheelWorkflowNeeds(selectTargets([], {event: 'push'}));
  for (const upstream of ['python-runtime-preparation', 'python-shared-wheels']) {
    assert.equal(scheduled(upstream, ready), true);
    assert.equal(scheduled(upstream, draft), false);
    assert.equal(scheduled(upstream, old), false);
  }
  for (const needs of [ready, draft, old]) {
    assert.equal(scheduled('python-wheels', needs), true);
    assert.equal(scheduled('python-wheels', needs, {}, true), false);
    for (const name of ['python_wheel_pair', 'python_runtime_only']) {
      const outputs: Record<string, string> = {...needs['select-targets'].outputs};
      delete outputs[name];
      assert.equal(scheduled('python-wheels', {...needs, 'select-targets': {result: 'success', outputs}}), false);
    }
  }
  const outputs = {...ready['select-targets'].outputs, python_runtime_only: 'true'};
  assert.equal(scheduled('python-wheels', {...ready, 'select-targets': {result: 'success', outputs}}), false);
  for (const result of ['failure', 'cancelled', 'skipped']) {
    assert.equal(scheduled('python-shared-wheels', {...ready, 'python-runtime-preparation': {result}}), false);
    assert.equal(scheduled('python-wheels', {...ready, 'python-shared-wheels': {result}}), false);
  }
  assert.equal(scheduled('python-wheels', {...old, 'python-shared-wheels': {result: 'success'}}), false);
  const shared = jobs['python-shared-wheels'];
  assert.equal(shared.steps.filter(step => step.run?.includes('--pair-runtime-preparation')).length, 1);
  const uploads = shared.steps.filter(step => step.uses?.startsWith('actions/upload-artifact@'));
  assert.deepEqual(uploads.filter(step => step.with.path.includes('/wheels/*.whl')).map(step => step.id), ['shared-cohort']);
});

test('the gate requires the selected differential pipeline run', () => {
  const selection = selectTargets(['src/unregistered/engine.mbt']);
  for (const result of ['failure', 'cancelled', 'skipped']) {
    const candidate = results(selection);
    candidate['pipeline-differential'] = {result};
    assert.throws(() => verifyGate(plan(selection), candidate, context), /pipeline-differential/u);
  }
});
test('aggregate workflow expressions run on mixed failures and skip only wholly unselected families', () => {
  for (const [name, groups] of [['client', ['client-packages', 'client-supported-versions', 'client-distribution', 'client-distribution-callers', 'client-distribution-packed', 'native-cli-installed', 'client-packed', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce', 'client-model-packed']]] as const) {
    assert.deepEqual(jobs[name].needs, groups);
    assert.match(jobs[name].if, /always\(\)/u);
    const skipped = Object.fromEntries(groups.map(group => [group, {result: 'skipped'}]));
    assert.equal(scheduled(name, skipped), false);
    for (const group of groups) for (const result of ['success', 'failure', 'cancelled', undefined]) {
      assert.equal(scheduled(name, {...skipped, [group]: {result}}), true, `${name}/${group}/${result}`);
    }
    assert.equal(scheduled(name, Object.fromEntries(groups.map(group => [group, {result: 'success'}]))), true);
    assert.equal(scheduled(name, skipped, {performance_matrix: true}), false);
  }
});

test('every heavy primitive is selected as one complete job and lint/spec always retain their tests', () => {
  const heavy = ['core', 'host', 'client-packages', 'client-readme-packed', 'client-direct-model', 'client-supported-versions', 'client-distribution', 'client-distribution-callers',
    'client-distribution-mutations', 'client-distribution-packed', 'client-packed', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce',
    'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native', 'proof-checks', 'pipeline-differential', 'native-macos', 'python-runtime-preparation', 'python-shared-wheels', 'python-wheels',
    'native-separated-network', 'workers', 'connector-addition', 'duckdb-node'];
  const full = pythonWheelWorkflowNeeds(selectTargets([], {event: 'push'}), '0.0.3');
  Object.assign(full['select-targets'].outputs, {deep_proofs: 'true', macos: 'true'});
  for (const name of heavy) {
    assert(jobs[name].needs.includes('select-targets'));
    assert.equal(scheduled(name, {'select-targets': {outputs: {profile: 'maintenance', targets: '["js"]', macos: 'false'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}}), false);
    assert.equal(scheduled(name, {...full, lint: {result: 'success'}, 'core-js': {result: 'success'},
      'native-cli-linux-local': {result: 'success'}, 'native-cli-installed': {result: 'success'}}), true, name);
    assert.equal(scheduled(name, {'select-targets': {outputs: {profile: '', targets: '[]', macos: 'true'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}}), false);
  }
  for (const result of ['failure', 'cancelled', 'skipped']) {
    assert.equal(scheduled('client-packed-query-native', {
      'select-targets': {outputs: {profile: 'full'}}, 'native-cli-installed': {result},
    }), false);
  }
  assert.deepEqual(jobs.check.needs, gateJobs);
  for (const name of ['lint', 'spec']) assert.deepEqual(jobs[name].needs, ['select-targets']);
  const lint = jobs.lint.steps.map(step => step.run ?? '');
  assert(lint.includes('node --test scripts/ci-evidence.test.mjs'));
  assert(lint.includes('node --test scripts/worktree-inventory.test.mjs'));
  const reporter = readFileSync(new URL('./ci-evidence.test.mjs', import.meta.url), 'utf8');
  for (const file of ['ci-artifact-reader.test.mjs', 'ci-artifacts.test.mjs', 'verification-actions.test.mjs']) {
    assert(reporter.includes(`import './${file}';`), `Missing retained reporter suite ${file}`);
  }
  assert(jobs.spec.steps.some(step => step.run?.includes('npm run check:spec')));
});

test('full integration cannot skip, omit or fail any actual CLI acceptance job', () => {
  for (const [name, script] of [['native-cli-linux-local-installed', 'test-native-cli-source-free-install.mjs'],
    ['native-cli-linux-local-mock', 'test-native-cli-mock-install.mjs']]) {
    assert(jobs[name].steps.some(step =>
      step.run?.includes(`node scripts/${script}`) && step['continue-on-error'] === undefined),
    `The required Local job must execute ${script}`);
  }
  const selection = selectTargets(['README.md'], {event: 'workflow_dispatch', mainIntegration: true, nativeMacos: false});
  for (const name of ['native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock']) {
    for (const result of ['missing', 'failure', 'cancelled', 'skipped']) {
      const needs = results(selection);
      if (result === 'missing') delete needs[name];
      else needs[name]!.result = result;
      assert.throws(() => verifyGate(plan(selection), needs, {...context, event: 'workflow_dispatch'}), new RegExp(name));
    }
  }
});

test('Draft preparation never publishes the required Ready and main check name', () => {
  const expression = jobs.check.name!.slice(3, -2).trim();
  for (const [event_name, pull_request, expected] of [
    ['pull_request', {draft: true}, 'draft-preparation'],
    ['pull_request', {draft: false}, 'check'],
    ['push', null, 'check'],
    ['schedule', null, 'check'],
    ['workflow_dispatch', null, 'check'],
  ]) {
    assert.equal(runInNewContext(expression, {github: {event_name, event: {pull_request}}}, {timeout: 100}), expected);
  }
});

test('actual final gate command fails closed for missing or corrupted plans', t => {
  const dir = mkdtempSync(join(tmpdir(), 'actql-pr-event-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  const eventPath = join(dir, 'event.json');
  writeFileSync(eventPath, JSON.stringify({action: 'synchronize', pull_request: {draft: false}}));
  const selection = maintenanceSelection(['docs/development.md']);
  const finalGate = jobs.check.steps.find(step => step.run?.includes('node scripts/ci-targets.mjs gate'));
  const prepare = jobs.check.steps.find(step => step.run === 'npm ci');
  const tools = jobs.check.steps.filter(step => step.uses?.startsWith('actions/setup-node@'));
  assert(finalGate && prepare);
  assert.equal(tools.length, 1, 'The same pinned Node prepares and runs the final gate');
  assert.equal(tools[0].with['node-version'], jobs['select-targets'].steps
    .find(step => step.uses?.startsWith('actions/setup-node@'))!.with['node-version']);
  assert.equal(tools[0].if, undefined);
  assert.equal(prepare.if, undefined, 'Failed selection still reaches the required gate');
  assert.equal(prepare['continue-on-error'], undefined);
  assert.equal(finalGate.if, undefined, 'Failed preparation cannot execute a stale gate');
  assert(jobs.check.steps.indexOf(tools[0]) < jobs.check.steps.indexOf(prepare));
  assert(jobs.check.steps.indexOf(prepare) < jobs.check.steps.indexOf(finalGate));
  const script = finalGate.run;
  const run = (value: string, needs = results(selection)) => spawnSync('bash', ['-eo', 'pipefail', '-c', script!
    .replaceAll('${{ needs.select-targets.outputs.plan }}', value)
    .replaceAll('${{ toJSON(needs) }}', JSON.stringify(needs))], {cwd: new URL('../', import.meta.url),
    encoding: 'utf8', env: {...process.env, CI_PLAN: '', RESULTS: '',
      CI_PLAN_PATH: join(dir, 'plan.json'), RESULTS_PATH: join(dir, 'results.json'),
      GITHUB_SHA: head, GITHUB_EVENT_NAME: 'pull_request', GITHUB_EVENT_PATH: eventPath, GITHUB_STEP_SUMMARY: ''}});
  const good = run(JSON.stringify(plan(selection)));
  assert.equal(good.status, 0, good.stderr);
  assert.match(good.stdout, /NOT APPLICABLE pipeline-differential/u);
  writeFileSync(eventPath, JSON.stringify({action: 'converted_to_draft', pull_request: {draft: true}}));
  const draftSelection = selectTargets(['scripts/ci-python-wheels.py'], {draft: true});
  const draftPlan = JSON.stringify(plan(draftSelection));
  const draftNeeds = results(draftSelection);
  const draftAttempt = run(draftPlan, draftNeeds);
  assert.equal(draftAttempt.status, 0, draftAttempt.stderr);
  assert.match(draftAttempt.stdout, /Draft preparation passed/u);
  const wrongProfile = run(JSON.stringify(plan(selection)));
  assert.notEqual(wrongProfile.status, 0);
  assert.match(wrongProfile.stderr, /requires the current Draft PR selection/u);
  for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
    const incomplete = run(draftPlan, {...draftNeeds, 'python-wheels': {result}});
    assert.notEqual(incomplete.status, 0);
    assert.match(incomplete.stderr, /python-wheels: expected success/u);
  }
  writeFileSync(eventPath, JSON.stringify({action: 'ready_for_review', pull_request: {draft: false}}));
  assert.equal(run(JSON.stringify(plan(selection))).status, 0);
  const staleDraft = run(draftPlan, draftNeeds);
  assert.notEqual(staleDraft.status, 0);
  assert.match(staleDraft.stderr, /Draft preparation is not merge verification/u);
  for (const value of ['', 'undefined', '{}', JSON.stringify({...plan(selection), sourceRevision: 'a'.repeat(40)})]) {
    assert.notEqual(run(value).status, 0);
  }
  for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
    const needs = Object.fromEntries(gateJobs.map(name => [name, {result: name === 'select-targets' ? result : 'skipped'}]));
    assert.equal(scheduled('check', needs), true, 'Failed selection must not skip the required final gate');
    assert.notEqual(run('', needs).status, 0, 'No selection output is not a valid unselected profile');
    const withPlan = run(JSON.stringify(plan(selection)), needs);
    assert.notEqual(withPlan.status, 0);
    assert.match(withPlan.stderr, /select-targets: expected success/u);
  }
});

test('CI JSON file input preserves originals and refuses conflicting, absent or malformed evidence', t => {
  const dir = mkdtempSync(join(tmpdir(), 'actql-ci-input-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  const path = join(dir, 'plan.json'), original = plan(selectTargets(['src/original.mbt']));
  writeFileSync(path, JSON.stringify(original));
  assert.deepEqual(readCiInput('CI_PLAN', {CI_PLAN_PATH: path}), original);
  assert.deepEqual(readCiInput('CI_PLAN', {CI_PLAN: JSON.stringify(original)}), original);
  assert.equal(readCiInput('CI_PLAN', {}), undefined);
  assert.throws(() => readCiInput('CI_PLAN', {CI_PLAN_PATH: path, CI_PLAN: '{}'}), /Conflicting/u);
  assert.throws(() => readCiInput('CI_PLAN', {CI_PLAN_PATH: join(dir, 'missing')}), {code: 'ENOENT'});
  for (const invalid of ['', '{', 'undefined']) {
    writeFileSync(path, invalid);
    assert.throws(() => readCiInput('CI_PLAN', {CI_PLAN_PATH: path}), SyntaxError);
  }
  // No fallback from an unreadable/malformed file to a different inline plan.
  assert.throws(() => readCiInput('CI_PLAN', {CI_PLAN_PATH: path, CI_PLAN: JSON.stringify(original)}), /Conflicting/u);
});

test('large CI plans reach the original aggregate through files without shell interpretation', t => {
  const dir = mkdtempSync(join(tmpdir(), 'actql-large-ci-plan-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  const selection = selectTargets(Array.from({length: 6000}, (_, i) => `src/changed/package-${i}/original-file.mbt`),
    {event: 'push'});
  selection.paths.push('src/$(touch injected)', 'src/`touch injected`');
  const original = JSON.stringify(plan(selection));
  assert(Buffer.byteLength(original) > 128 * 1024, 'Exceed Linux single-environment-string limit');
  const outcomes = results(selection);
  // The real needs object repeats the full plan in select-targets outputs.
  outcomes['select-targets']!.outputs = {plan: original};
  for (const [job, name] of [['focused-tests', 'Check package and execute changed tests plus owning JS family'],
    ['core-js', 'Test common core'], ['core-common', 'Test common core'], ['core-darwin', 'Test common core'],
    ['check', 'Require every selected integration obligation']]) {
    const step = (job === 'native' ? [...nativeCases('native'), ...jobs['native-http'].steps] : jobs[job].steps).find(step => step.name === name);
    assert.equal(step!.env.CI_PLAN, undefined, job);
    assert.equal(step!.env.CI_PLAN_PATH, '${{ runner.temp }}/actql-ci-plan.json', job);
  }
  const step = jobs.check.steps.find(step => step.name === 'Require every selected integration obligation');
  const run = (value: string, needs = outcomes, revision = head) => {
    const script = step!.run!.replaceAll('${{ needs.select-targets.outputs.plan }}', value)
      .replaceAll('${{ toJSON(needs) }}', JSON.stringify(needs));
    const scriptPath = join(dir, 'step.sh');
    writeFileSync(scriptPath, script);
    return spawnSync('bash', ['-eo', 'pipefail', scriptPath], {cwd: new URL('../', import.meta.url),
      encoding: 'utf8', env: {...process.env, CI_PLAN: '', RESULTS: '',
        CI_PLAN_PATH: join(dir, 'plan.json'), RESULTS_PATH: join(dir, 'results.json'),
        GITHUB_SHA: revision, GITHUB_EVENT_NAME: 'push', GITHUB_STEP_SUMMARY: ''}});
  };
  const good = run(original);
  assert.equal(good.status, 0, good.stderr);
  assert.match(good.stdout, /PASS core/u);
  assert.equal(readFileSync(join(dir, 'plan.json'), 'utf8'), original + '\n');
  assert.notEqual(run('{}').status, 0);
  assert.notEqual(run(original, outcomes, 'a'.repeat(40)).status, 0);
  assert.notEqual(run(original, {...outcomes, core: {result: 'failure'}}).status, 0);
  assert(!readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')
    .includes('CI_PLAN: ${{ needs.select-targets.outputs.plan }}'));
  assert.throws(() => readFileSync(new URL('../injected', import.meta.url)), {code: 'ENOENT'});
});

test('large CI plans launch both original portable Core step command sequences', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-core-ci-transport-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  mkdirSync(join(root, 'bin'));
  const selection = selectTargets(Array.from({length: 6000}, (_, i) => `src/package-${i}/original-code.mbt`),
    {event: 'push'});
  const original = JSON.stringify(plan(selection));
  assert(Buffer.byteLength(original) > 128 * 1024);
  // Only process/argument transport is under test: no compiler or product
  // runtime is invoked by these executable recording ports.
  const recorder = `#!${process.execPath}\nconst fs = require('node:fs');
    const plan = JSON.parse(fs.readFileSync(process.env.CI_PLAN_PATH, 'utf8'));
    fs.appendFileSync(process.env.CALLS, JSON.stringify({
      command: require('node:path').basename(process.argv[1]), args: process.argv.slice(2),
      revision: plan.sourceRevision, paths: plan.selection.paths.length}) + '\\n');\n`;
  const recordingPort = recorder + `
    if (process.env.FAIL_CASE && process.argv.at(-1) === process.env.FAIL_CASE) process.exit(23);\n`;
  for (const command of ['moon', 'node']) {
    writeFileSync(join(root, 'bin', command), recordingPort, {mode: 0o755});
  }
  writeFileSync(join(root, 'bin/getconf'), '#!/bin/sh\nprintf "2\\n"\n', {mode: 0o755});
  const step = jobs['core-common'].steps.find(step => step.name === 'Test common core');
  for (const target of ['js', 'wasm']) {
    const script = step!.run!.replaceAll('${{ needs.select-targets.outputs.plan }}', original)
      .replaceAll('${{ matrix.target }}', target)
      .replaceAll('${{ needs.select-targets.outputs.moon_test_selection }}', 'false');
    const scriptPath = join(root, `${target}.sh`), calls = join(root, `${target}.jsonl`);
    writeFileSync(scriptPath, script);
    const child = spawnSync('bash', ['-eo', 'pipefail', scriptPath], {encoding: 'utf8',
      env: {...process.env, CI_PLAN: '', CI_PLAN_PATH: join(root, 'plan.json'),
        PATH: `${join(root, 'bin')}:/usr/bin:/bin`, CALLS: calls}});
    assert.equal(child.status, 0, child.stderr);
    const observed = readFileSync(calls, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const {command, args} = observed[0];
    assert.deepEqual([command, ...args], target === 'wasm'
      ? ['node', 'scripts/ci-moon-tests.mjs', 'wasm', '--all']
      : ['moon', 'test', '--target', 'js', '--deny-warn', '-j', '2']);
    if (target === 'js') assert(observed.every(entry => entry.command === 'moon'));
    // The Wasm branch below checks each actual required case/argument and
    // producer prerequisite; an old number of node calls is not its contract.
    if (target === 'wasm') {
      assert.deepEqual(observed[1].args, ['test', '--target', 'wasm', '--release', '--build-only',
        '--deny-warn', '-j', '2', 'src/client_host_wasm', '--filter', '*exported validation reaches*']);
      const requiredCases = ['saved_lookup_validation_dispatch_wbtest.mbt',
        'non_sdk_source_restore_wbtest.mbt', 'managed_task_current_wbtest.mbt', 'sdk_row_original_wbtest.mbt', 'journal_decode_originals_wbtest.mbt', 'submission_decode_prefix_wbtest.mbt'];
      assert.deepEqual(observed.slice(2).map(entry => entry.args), requiredCases.map(name => [
        'scripts/test-python-local-metadata-wasm.mjs',
        '_build/wasm/release/test/client_host_wasm/client_host_wasm.whitebox_test.wasm',
        '_build/wasm/release/test/client_host_wasm/__whitebox_test_info.json', name]));
      for (const failedCase of requiredCases) {
        const failedCalls = join(root, `wasm-failed-${failedCase}.jsonl`);
        const failed = spawnSync('bash', ['-eo', 'pipefail', scriptPath], {encoding: 'utf8',
          env: {...process.env, CI_PLAN: '', CI_PLAN_PATH: join(root, 'plan.json'),
            PATH: `${join(root, 'bin')}:/usr/bin:/bin`, CALLS: failedCalls,
            FAIL_CASE: failedCase}});
        assert.equal(failed.status, 23, failed.stderr);
        const actual = readFileSync(failedCalls, 'utf8').trim().split('\n').map(line => JSON.parse(line));
        // Preserve each original prerequisite and stop at the actual failed
        // case; later required cases must never run after an earlier failure.
        const failedIndex = observed.findIndex(entry => entry.command === 'node' &&
          entry.args.at(-1) === failedCase);
        assert(failedIndex >= 0);
        assert.deepEqual(actual, observed.slice(0, failedIndex + 1));
      }
    }
    assert(observed.every(entry => entry.revision === head && entry.paths === selection.paths.length));
    assert.equal(readFileSync(join(root, 'plan.json'), 'utf8'), original + '\n');
  }
});

test('real Git raw changes admit a regular modification and reject structural changes', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-ci-maintenance-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !name.startsWith('GIT_')));
  Object.assign(env, {GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null'});
  const git = (args: readonly string[]) => {
    const result = spawnSync('git', args, {cwd: root, env, encoding: 'utf8'});
    assert.equal(result.status, 0, result.stderr);
    return result.stdout;
  };
  git(['init', '--quiet']);
  git(['config', 'user.name', 'Maintenance Fixture']);
  git(['config', 'user.email', 'maintenance@example.invalid']);
  git(['config', 'commit.gpgsign', 'false']);
  git(['config', 'core.filemode', 'true']);
  mkdirSync(join(root, 'docs'));
  const path = join(root, 'docs/development.md');
  const original = readFileSync(new URL('../docs/development.md', import.meta.url), 'utf8');
  writeFileSync(path, original);
  git(['add', '.']); git(['commit', '--quiet', '-m', 'Original regular file']);
  const base = git(['rev-parse', 'HEAD']).trim();
  const inspect = () => {
    git(['add', '--all']); git(['commit', '--quiet', '-m', 'Fixture change']);
    const change = readChanges({pull_request: {base: {sha: base}}}, git);
    return selectTargets(change.paths, change);
  };
  writeFileSync(path, original + '\nChanged developer instructions about hash reports\n');
  assert.equal(inspect().profile, 'maintenance');
  chmodSync(path, 0o755);
  assert.equal(inspect().profile, 'full');
  git(['reset', '--hard', base]);
  git(['mv', 'docs/development.md', 'docs/verification-actions.md']);
  assert.equal(inspect().profile, 'full');
  git(['reset', '--hard', base]);
  writeFileSync(join(root, 'docs/ci-artifact-analysis.md'), 'New documentation\n');
  assert.equal(inspect().profile, 'full');
  git(['reset', '--hard', base]);
  git(['rm', 'docs/development.md']);
  assert.equal(inspect().profile, 'full');
});


test('unclassified proof records use the proof tooling jobs without a historical declaration profile', () => {
  const path = 'proofs/relation-pipeline/new-record.json';
  const selected = validateSelection(selectTargets([path]));
  assert.equal(selected.profile, 'tooling');
  for (const name of ['proof-checks', 'pipeline-differential']) assert.equal(gateJobRequired(selected, name), true);
  assert.throws(() => validateSelection({...selected, profile: 'declaration'}), /Invalid selection profile/u);
  assert.throws(() => validateSelection({...selected, declarationChanges: []}), /Invalid selection fields/u);
});

test('normal workflow has no historical declaration admission or artifact requirement', () => {
  assert.deepEqual(jobs.preflight.needs, ['select-targets']);
  for (const job of Object.values(jobs)) {
    for (const step of job.steps ?? []) {
      assert(!step.run?.includes('proofs/relation-pipeline/history.mjs'));
      assert(!step.with?.path?.includes('current-foundation.json'));
      assert(!step.if?.includes("profile == 'declaration'"));
    }
  }
});

test('main cumulative product changes retain all backend coverage even for portable PR paths', () => {
  for (const paths of [['proofs/relation-pipeline/new-record.json', 'src/source_span/span.mbt'], ['src/source_span/span.mbt'], ['README.md']]) {
    const selected = validateSelection(selectTargets(paths, {event: 'push', mainIntegration: false}));
    assert.equal(selected.profile, 'full'); assert.deepEqual(selected.targets, all); assert.equal(selected.macos, true);
  }
});
test('normal selection needs no Actions token or history API permission', () => {
  assert.deepEqual(workflow.permissions, {contents: 'read'});
  assert.deepEqual(jobs['select-targets'].permissions, {contents: 'read'});
  const select = jobs['select-targets'].steps.find(step => step.id === 'select');
  assert.equal(select!.env.GITHUB_TOKEN, undefined);
  assert(jobs.lint.steps.some(step => step.run?.includes('scripts/ci-main-base.test.mjs')));
});


test('PR lifecycle uses current event Draft state; ready and later heads retain normal coverage', () => {
  const product = ['src/execution_relation/product.mbt'];
  for (const action of ['opened', 'synchronize', 'reopened', 'converted_to_draft']) {
    const draft = pullRequestDraft('pull_request', {action, pull_request: {draft: true}});
    const selection = validateSelection(selectTargets(product, {draft}));
    assert.equal(selection.profile, 'draft', action);
    assert.equal(selection.macos, false);
    assert.throws(() => verifyGate(plan(selection), results(selection), {...context, draft}), /awaiting ready_for_review/u);
  }
  for (const action of ['opened', 'synchronize', 'reopened', 'ready_for_review']) {
    const draft = pullRequestDraft('pull_request', {action, pull_request: {draft: false}});
    const selection = validateSelection(selectTargets(product, {draft}));
    assert.equal(selection.profile, 'full', action);
    assert.deepEqual(selection.targets, all);
    assert.equal(verifyGate(plan(selection), results(selection), {...context, draft}).length, gateJobs.length);
    assert.throws(() => verifyGate(plan(selection), results(selection), {...context, sourceRevision: 'a'.repeat(40), draft}), /another checkout/u);
  }
  for (const payload of [{}, {action: 'synchronize', pull_request: {draft: 'false'}},
    {action: 'ready_for_review', pull_request: {draft: true}},
    {action: 'converted_to_draft', pull_request: {draft: false}}]) {
    assert.throws(() => pullRequestDraft('pull_request', payload as Parameters<typeof pullRequestDraft>[1]));
  }
  const ready = maintenanceSelection(['docs/development.md']);
  assert.equal(selectTargets(ready.paths, {draft: false, maintenanceChanges: ready.maintenanceChanges}).profile, 'maintenance');
  assert.throws(() => verifyGate(plan(ready), results(ready), {...context, draft: true}), /awaiting ready_for_review/u);
  assert.equal(pullRequestDraft('workflow_dispatch', {pull_request: {draft: true}}), null);
  assert.equal(selectTargets(product, {event: 'workflow_dispatch', draft: true}).profile, 'full');
});

test('Unrelated Draft cannot start product, packed, proof or backend jobs; final gate still runs', () => {
  const heavy = ['core', 'host', 'client-packages', 'client-readme-packed', 'client-direct-model', 'client-supported-versions', 'client-distribution', 'client-distribution-callers',
    'client-distribution-mutations', 'client-distribution-packed', 'client-packed', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce',
    'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native', 'proof-checks', 'pipeline-differential', 'proof-mutations',
    'native-macos', 'python-runtime-preparation', 'python-shared-wheels', 'python-wheels', 'native-separated-network',
    'workers', 'connector-addition', 'duckdb-node'];
  for (const profile of ['draft', 'draft-focused']) {
    const needs = {'select-targets': {outputs: {profile, targets: '["js"]', macos: 'false'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}};
    for (const name of heavy) assert.equal(scheduled(name, needs), false, `${profile}/${name}`);
    assert.equal(scheduled('focused-tests', needs), profile === 'draft-focused');
    for (const name of ['preflight', 'lint', 'spec', 'check']) assert.equal(scheduled(name, needs), true, name);
  }
  // Converted-to-draft and ready events have the same PR ref/group. The existing
  // cancel-in-progress expression supersedes prior preparation/full attempts.
  assert(workflow.concurrency.group.includes('${{ github.ref }}'));
  assert.equal(workflow.concurrency['cancel-in-progress'], "${{ !inputs.performance_matrix && github.ref != 'refs/heads/main' }}");
});

function draftStepEnabled(step: WorkflowStep, profile: string) {
  if (!step.if) return true;
  const expression = step.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  return Function('needs', 'startsWith', `return (${expression});`)(
    {'select-targets': {outputs: {profile}}}, (value: string, prefix: string) => value.startsWith(prefix));
}
test('Explorer components require original built assets and keep Draft preparation source-only', () => {
  const steps = jobs.lint.steps;
  const types = steps.filter(step => step.name === 'Check Explorer browser and Node types');
  const prepare = steps.filter(step => step.name === 'Build Explorer component assets');
  const consume = steps.filter(step => step.name === 'Test Explorer gateway and UI components');
  const draftInstall = steps.find(step => step.run === 'npm ci');
  const readyInstall = steps.find(step => step.uses === './.github/actions/setup-toolchain');
  assert.equal(types.length, 1);
  assert.equal(prepare.length, 1); assert.equal(consume.length, 1);
  assert.equal(types[0].run, 'npm run check:explorer-types');
  assert.equal(types[0]['continue-on-error'], undefined);
  assert(draftInstall && readyInstall);
  assert(steps.indexOf(draftInstall) < steps.indexOf(types[0]));
  assert(steps.indexOf(readyInstall) < steps.indexOf(types[0]));
  assert(steps.indexOf(types[0]) < steps.indexOf(prepare[0]));
  for (const profile of ['draft', 'draft-focused', 'full', 'maintenance', 'focused-tests']) {
    assert.equal(draftStepEnabled(types[0], profile), true);
  }
  assert.equal(draftStepEnabled(types[0], 'documentation'), false);
  assert.equal(draftStepEnabled(draftInstall, 'draft'), true);
  assert.equal(draftStepEnabled(readyInstall, 'full'), true);
  assert.equal(prepare[0].run, 'npm run build --prefix packages/explorer');
  assert.equal(consume[0].run, 'node scripts/local-checks.mjs test node --timeout-seconds 120 --kill-grace-seconds 5 -- packages/explorer/*.test.mjs packages/explorer-ui/*.test.mjs');
  assert(steps.indexOf(prepare[0]) < steps.indexOf(consume[0]));
  for (const step of [prepare[0], consume[0]]) {
    assert.equal(step['continue-on-error'], undefined);
    for (const profile of ['draft', 'draft-focused']) assert.equal(draftStepEnabled(step, profile), false);
    for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(step, profile), true);
  }
});
test('fast health monitor harness runs in PR and Draft lint without enabling the main-only campaign', () => {
  const command = 'node scripts/local-checks.mjs test node --timeout-seconds 120 --kill-grace-seconds 5 -- scripts/health-monitor.test.mjs';
  const selected = jobs.lint.steps.filter(step => step.run === command);
  assert.equal(selected.length, 1);
  assert.equal(selected[0]['continue-on-error'], undefined);
  for (const profile of ['draft', 'draft-focused', 'focused-tests', 'maintenance', 'full']) {
    assert.equal(draftStepEnabled(selected[0], profile), true);
  }
  assert.deepEqual(jobs.lint.needs, ['select-targets']);
  assert(!jobs.lint.steps.some(step => step.run?.includes('npm run health:quick')));
});
test('Draft excludes compiler API and full specification work while Ready runs both', () => {
  // Check scheduling obligations, not a second copy of every lint command.
  // Cheap tests may be added, reordered or regrouped without changing this contract.
  for (const [name, command] of [
    ['preflight', 'node scripts/check-moonbit-api.mjs'],
    ['spec', 'npm run check:spec-after-preflight'],
  ]) {
    const selected = jobs[name].steps.filter(step => step.run === command);
    assert.equal(selected.length, 1, `${name}: required check is missing or duplicated`);
    assert.notEqual(selected[0]['continue-on-error'], true);
    for (const profile of ['draft', 'draft-focused']) {
      assert.equal(draftStepEnabled(selected[0], profile), false, `${name}/${profile}`);
    }
    for (const profile of ['full', 'maintenance', 'focused-tests']) {
      assert.equal(draftStepEnabled(selected[0], profile), true, `${name}/${profile}`);
    }
  }
  for (const name of ['lint', 'spec']) {
    assert(!jobs[name].steps.some(step => draftStepEnabled(step, 'draft') &&
      (step.uses === './.github/actions/setup-toolchain' || step.uses?.startsWith('actions/setup-python@'))));
  }
});

test('public jobs do not require an activation variable; private and unknown repositories stay excluded', () => {
  const guard = "github.event.repository.visibility == 'public' && toJSON(github.event.repository.private) == 'false'";
  const workflows = ['ci', 'performance-matrix', 'packed-query-evidence-probe', 'health-monitor']
    .map(name => parse(readFileSync(new URL(`../.github/workflows/${name}.yml`, import.meta.url), 'utf8')) as CIWorkflow);
  for (const workflow of workflows) for (const [name, job] of Object.entries(workflow.jobs)) {
    assert(job.if.startsWith('${{ ' + guard), name);
    assert(!job.if.includes('vars.'), name);
    const expression = job.if.slice(4, 4 + guard.length);
    for (const [visibility, privateFlag, expected] of [
      ['public', false, true], ['private', true, false], ['public', true, false],
      [undefined, false, false], ['public', undefined, false], ['public', null, false],
      ['public', 0, false], ['public', 'false', false],
    ]) {
      assert.equal(runInNewContext(expression, {
        github: {event: {repository: {visibility, private: privateFlag}}}, toJSON: JSON.stringify}, {timeout: 100}), expected, name);
    }
  }
  for (const name of ['check', 'client']) assert(jobs[name].if.includes('always()'), name);
});

test('automatic main integration remains full without cumulative evidence', () => {
  const cases = [
    {paths: ['proofs/relation-pipeline/new-record.json']},
    {paths: ['docs/development.md'], maintenanceChanges: changes(['docs/development.md'])},
    {paths: []},
  ];
  for (const inputs of cases) {
    const selected = validateSelection(selectTargets(inputs.paths, {...inputs, event: 'push'}));
    assert.equal(selected.profile, 'full');
    assert.deepEqual(selected.targets, all); assert.equal(selected.macos, true);
    const lines = verifyGate(plan(selected), results(selected), {...context, event: 'push'});
    assert(!lines.some(line => line.startsWith('NOT APPLICABLE core')));
  }
});

test('Source profile custody runs once beside original profile intake after preparation', () => {
  const files = ['adapters/host-node/source-profile-json.test.mjs',
    'adapters/host-node/source-profile-custody.test.mjs'];
  const steps = jobs['client-distribution-callers'].steps;
  const owners = files.map(file => {
    const selected = Object.values(jobs).flatMap(job => job.steps ?? [])
      .filter(step => step.run?.split(/\s+/u).includes(file));
    assert.equal(selected.length, 1, file);
    return selected[0];
  });
  assert.equal(owners[0], owners[1]);
  const [owner] = owners, args = owner.run!.trim().split(/\s+/u);
  assert.deepEqual(args.slice(0, 5), ['node', 'scripts/local-checks.mjs', 'test', 'node', '--']);
  assert(!args.some(argument => /^--test-(?:name|skip|only)/u.test(argument)));
  assert.equal(owner.if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(owner['continue-on-error'], undefined);
  assert(steps.findIndex(step => step.id === 'distribution-preparation') < steps.indexOf(owner));
  const command = (JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {scripts: Record<string, string>})
    .scripts['check:distribution-client'].split(/\s+/u);
  for (const file of files) assert.equal(command.filter(argument => argument === file).length, 1, file);
});

test('REST demand controls have one prepared public package owner without narrowing CI admission', () => {
  const file = 'adapters/host-node/rest-source-initial-material.test.mjs';
  const {scripts}: {scripts: Record<string, string>} = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  assert.equal(scripts['test:remote-site-runtime'].split(/\s+/u).includes(file), false);
  const recipes = scripts['check:distribution-client'].split(' && ')
    .filter(command => command.split(/\s+/u).includes(file));
  assert.equal(recipes.length, 1);
  assert.equal(recipes[0].split(/\s+/u).filter(argument => argument === file).length, 1);
  const steps = jobs['client-distribution'].steps;
  const owners = steps.filter(step => step.name === 'Test source-backed distribution contracts');
  assert.equal(owners.length, 1);
  const [owner] = owners;
  // The original local command and CI's split command need not contain every
  // identical peer test. Require this whole module's real Node entrance once.
  const arguments_ = owner.run!.trim().split(/\s+/u);
  assert.deepEqual(arguments_.slice(0, 2), ['node', '--test']);
  assert.equal(arguments_.filter(argument => argument === file).length, 1);
  assert(!arguments_.some(argument => /^--test-(?:name|skip|only)/u.test(argument)));
  assert.equal(owner.if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(owner['continue-on-error'], undefined);
  assert(jobs['client-distribution'].needs.includes('client-packages'));
  const runtime = steps.findIndex(step => step.run === 'node scripts/build-runtime-packages.mjs local-node run-host-core');
  const adapters = steps.findIndex(step => step.run === 'node scripts/build-local-node-adapters.mjs');
  const prepared = steps.findIndex(step => step.id === 'distribution-preparation');
  assert(runtime >= 0 && runtime < adapters && adapters < prepared && prepared < steps.indexOf(owner));
  assert.equal(Object.values(jobs).flatMap(job => job.steps ?? [])
    .filter(step => step.run?.split(/\s+/u).includes(file)).length, 1);

  for (const options of [{draft: false}, {draft: false, focusedTests: {}, focusedChanges: {}},
    {draft: true}, {draft: true, focusedTests: {}, focusedChanges: {}}, {event: 'push'}]) {
    const selection = selectTargets([file], options as Parameters<typeof selectTargets>[1]);
    const full = options.draft !== true;
    assert.equal(selection.profile, full ? 'full' : 'draft');
    assert.equal(gateJobRequired(selection, 'client-distribution'), full);
    // The prior Host owner and new prepared owner retain the SAME runtime
    // applicability. Draft preparation is not silently promoted to acceptance.
    assert.equal(gateJobRequired(selection, 'host'), full);
    for (const name of ['host', 'client-distribution']) {
      // Read the existing workflow's profile entrance; do not reinterpret
      // GitHub expression syntax as a second JavaScript condition engine.
      assert(jobs[name].if.includes("needs.select-targets.outputs.profile == 'full'"));
    }
    if (full) {
      verifyGate(plan(selection), results(selection), {...context, event: selection.event});
      for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
        assert.throws(() => verifyGate(plan(selection),
          {...results(selection), 'client-distribution': {result}},
          {...context, event: selection.event}));
      }
    }
  }
});

test('distribution isolates pinned provider tests with their required GC recipe', () => {
  const {scripts}: {scripts: Record<string, string>} = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  // client-ci executes this same recipe to check type-gate ordering and refusal.
  const providerTests = scripts['check:provider-ai-sdk'].split(' && ')
    .map(command => command.trim().split(/\s+/u))
    .filter(args => args[1] === 'scripts/local-checks.mjs');
  assert.equal(providerTests.length, 1);
  const [provider] = providerTests;
  assert.deepEqual(provider.slice(0, 4), ['node', 'scripts/local-checks.mjs', 'test', 'node']);
  const separator = provider.indexOf('--');
  assert(separator > 3);
  for (const option of ['--timeout-seconds', '--kill-grace-seconds']) {
    const index = provider.indexOf(option);
    assert(index > 3 && index + 1 < separator, option);
    const seconds = Number(provider[index + 1]);
    assert(Number.isSafeInteger(seconds) && seconds > 0, option);
  }
  for (const required of ['--expose-gc', 'packages/provider-ai-sdk/*.test.mjs']) {
    assert.equal(provider.slice(separator + 1).filter(value => value === required).length, 1, required);
  }
  assert(!scripts['check:distribution-client'].includes('npm run check:provider-ai-sdk'));
  assert.equal(scripts['postcheck:distribution-client'], 'npm run check:provider-ai-sdk && npm run check:otel-node');
  assert(!scripts['check:distribution-client'].includes('packages/provider-ai-sdk/*.test.mjs'));
  const steps = jobs['client-distribution'].steps;
  assert(!steps.some(step => step.run === 'npm run postcheck:distribution-client'));
  for (const command of scripts['postcheck:distribution-client'].split(' && ')) {
    const selected = steps.filter(step => step.run === command);
    assert.equal(selected.length, 1);
    assert.equal(selected[0].if, steps.find(step => step.name === 'Test source-backed distribution contracts')!.if);
    assert.equal(selected[0]['continue-on-error'], undefined);
    assert(steps.indexOf(steps.find(step => step.run === 'npm ci --prefix packages/provider-ai-sdk --ignore-scripts --legacy-peer-deps')!) < steps.indexOf(selected[0]));
  }
  assert(steps.some(step => step.run === 'npm ci --prefix packages/provider-ai-sdk --ignore-scripts --legacy-peer-deps'));
  for (const step of steps.filter(step => step.run?.startsWith('node --test '))) {
    assert(!step.run!.includes('packages/provider-ai-sdk/*.test.mjs'));
    assert(!step.run!.includes('--expose-gc'));
  }
});

test('normal distribution keeps original Request resource and cleanup regressions selected once', () => {
  const command = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
    .scripts['check:distribution-client'];
  const selected: string[] = command.split(/\s+/u);
  for (const file of [
  "adapters/host-node/metadata-capacity-public.test.mjs",
  "adapters/host-node/local-result-read-wire-workspace.test.mjs",
  "adapters/host-node/installed-duckdb-source-owner.test.mjs",
  "adapters/host-node/table-owned-site-retirement.test.mjs",
  "adapters/host-node/table-original-metadata.test.mjs",
  "adapters/host-node/content-pre-record-retirement.test.mjs",
  "adapters/host-node/effect-capture-connection.test.mjs",
  "adapters/host-node/effect-capture-resources.test.mjs",
  "adapters/host-common/recovered-effect-capture-control.test.mjs",
  "adapters/host-node/effect-publication-binding.test.mjs",
  "adapters/host-common/deferred-catalog-control.test.mjs",
  "adapters/host-node/request-content-graph-resources.test.mjs",
  "adapters/host-node/request-keyed-prefix-execution.test.mjs",
  "adapters/host-node/acquired-effect-keyed-prefix.test.mjs",
  "adapters/host-node/acquired-effect-keyed-publication.test.mjs",
  "adapters/host-node/acquired-direct-publication.test.mjs",
  "adapters/host-node/original-retention-rebinding.test.mjs",
  "adapters/host-node/source-keyed-adoption-original.test.mjs",
  "adapters/host-node/local-file-keyed-effect-current.test.mjs",
  "adapters/host-node/request-model-material-resources.test.mjs",
  "adapters/host-node/request-model-source-ledger.test.mjs",
  "adapters/store-local/private-evidence-consumer-lifetime.test.mjs",
  "adapters/host-node/request-domain-source-preflight.test.mjs",
  "adapters/host-node/content-execution-alias-retirement.test.mjs"
]) {
    assert.equal(selected.filter(value => value === file).length, 1, file);
  }
  const recoveredCapture = 'adapters/host-common/recovered-effect-capture-control.test.mjs';
  const captureSteps = jobs['client-distribution-callers'].steps.filter(step =>
    step.run?.includes('adapters/host-node/effect-capture-resources.test.mjs'));
  assert.equal(captureSteps.length, 1);
  assert.equal(captureSteps[0].run!.split(/\s+/u).filter(value => value === recoveredCapture).length, 1);
  assert.equal(captureSteps[0].run!.split(/\s+/u).filter(value => value === 'adapters/host-node/effect-publication-binding.test.mjs').length, 1);
  assert.equal(captureSteps[0].run!.split(/\s+/u).filter(value => value === 'adapters/host-common/deferred-catalog-control.test.mjs').length, 1);
  for (const file of ['adapters/host-node/acquired-effect-keyed-prefix.test.mjs',
    'adapters/host-node/acquired-effect-keyed-publication.test.mjs',
    'adapters/host-node/acquired-direct-publication.test.mjs',
    'adapters/host-node/original-retention-rebinding.test.mjs',
    'adapters/host-node/source-keyed-adoption-original.test.mjs',
    'adapters/host-node/local-file-keyed-effect-current.test.mjs']) {
    assert.equal(captureSteps[0].run!.split(/\s+/u).filter(value => value === file).length, 1);
  }
  assert.equal(captureSteps[0].if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(captureSteps[0]['continue-on-error'], undefined);
});


test('main CLI selects full checks from a fresh checkout without API token or previous run history', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-ci-main-direct-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const command = (args: string[]) => {
    const result = spawnSync('git', args, {cwd: root, encoding: 'utf8'});
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim();
  };
  command(['init', '-q']); command(['config', 'user.name', 'CI fixture']);
  command(['config', 'user.email', 'fixture@example.invalid']);
  writeFileSync(join(root, 'fixture.txt'), 'current source\n');
  writeFileSync(join(root, 'package.json'), JSON.stringify({version: '0.0.1'}));
  command(['add', 'fixture.txt', 'package.json']); command(['commit', '-qm', 'fixture']);
  const revision = command(['rev-parse', 'HEAD']);
  const payloadPath = join(root, 'event.json'), output = join(root, 'output');
  writeFileSync(payloadPath, JSON.stringify({ref: 'refs/heads/main', after: revision}));
  const result = spawnSync(process.execPath, [new URL('./ci-targets.mjs', import.meta.url).pathname], {
    cwd: root, encoding: 'utf8', env: {...process.env, GITHUB_EVENT_NAME: 'push',
      GITHUB_REF: 'refs/heads/main', GITHUB_SHA: revision, GITHUB_EVENT_PATH: payloadPath,
      GITHUB_OUTPUT: output, GITHUB_STEP_SUMMARY: '', GITHUB_TOKEN: '', GH_TOKEN: ''},
  });
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(readFileSync(output, 'utf8').split('\n').find(row => row.startsWith('plan='))!.slice(5));
  assert.equal(plan.sourceRevision, revision);
  assert.match(readFileSync(output, 'utf8'), /^python_wheels=true$/mu);
  assert.equal(plan.selection.profile, 'full');
  assert.deepEqual(plan.selection.targets, ['js', 'wasm', 'native']);
  assert.equal(plan.selection.macos, true);
  assert.equal(Object.hasOwn(plan.selection, 'mainBaseline'), false);
  assert.deepEqual(plan.selection.paths, []);
});

test('neutral ABI and existing Host source changes retain required current families and unknown fallback', () => {
  for (const path of ['src/client_host_wasm/host.mbt', 'spec/contracts/core-wasm-abi.generated.json',
    'scripts/generate-local-wasm-abi.py', 'packages/python-sdk/src/actql_sdk/_local_wasm_abi.py']) {
    const selection = selectTargets([path]);
    assert.equal(selection.profile, 'full', path);
    assert.deepEqual(selection.targets, ['js', 'wasm', 'native'], path);
    assert.equal(pythonWheelAcceptanceRequired(selection), true, path);
    for (const name of ['select-targets', 'preflight', 'lint', 'core', 'host', 'client', 'native', 'python-wheels']) {
      assert.equal(gateJobRequired(selection, name), true, `${path}/${name}`);
      for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
        assert.throws(() => verifyGate(plan(selection), {...results(selection), [name]: {result}}, context));
      }
    }
    verifyGate(plan(selection), results(selection), context);
  }
});

test('select Mac wheel and workload platforms from affected inputs and event scope', () => {
  const ordinary = ['src/source_frontend/lower.mbt'];
  const loader = ['packages/python-sdk/src/actql_sdk/_local_distribution.py'];
  const releaseVersion = ['scripts/release-version.mts'];
  const physical = ['src/platform_native/sqlite/moon.pkg'];
  const both = ['toolchain.json'];
  const matrix = (selection: Selection) => pythonWheelMatrix(selection).include.map(({platform}) => platform);
  type WheelSelectionCase = [string[], NonNullable<Parameters<typeof selectTargets>[1]>, boolean, string[]];
  const cases: WheelSelectionCase[] = [
    [ordinary, {}, false, ['linux-x64']],
    [loader, {}, false, ['linux-x64', 'darwin-arm64']],
    [releaseVersion, {draft: false}, false, ['linux-x64', 'darwin-arm64']],
    [physical, {}, true, ['linux-x64']],
    [both, {}, true, ['linux-x64', 'darwin-arm64']],
    [[], {}, true, ['linux-x64', 'darwin-arm64']],
    [ordinary, {failure: 'diff unavailable'}, true, ['linux-x64', 'darwin-arm64']],
    [[], {draft: true}, false, ['linux-x64']],
    [both, {draft: true}, false, ['linux-x64']],
    [releaseVersion, {draft: true}, false, ['linux-x64']],
    [ordinary, {event: 'push'}, true, ['linux-x64', 'darwin-arm64']],
    [[], {event: 'workflow_dispatch'}, false, ['linux-x64', 'darwin-arm64']],
    [[], {event: 'workflow_dispatch', nativeMacos: true}, true, ['linux-x64', 'darwin-arm64']],
  ];
  for (const [paths, options, macos, wheels] of cases) {
    const selection = selectTargets(paths, options);
    assert.equal(selection.macos, macos, selection.reason);
    assert.deepEqual(matrix(selection), wheels, selection.reason);
    const needs = pythonWheelWorkflowNeeds(selection);
    for (const job of ['native-macos-workloads', 'native-http-macos', 'native-macos'])
      assert.equal(scheduled(job, needs), macos, job);
    for (const job of ['native-workloads', 'native-http', 'core-darwin'])
      assert.equal(scheduled(job, needs), !options.draft, job);
    assert.equal(scheduled('python-wheels', needs), true);
  }
});

test('shared workflow changes select Mac runners only when the corresponding build recipe changes', () => {
  const path = '.github/workflows/ci.yml';
  const base = 'a'.repeat(40);
  const fixture = (wheel: string, native: string, other: string, {wheelRunner = 'macos-15', workloadRunner = 'macos-15'} = {}) => `jobs:
  python-wheels:
    runs-on: ${wheelRunner}
    steps: [{run: ${wheel}}]
  native-macos-workloads:
    runs-on: ${workloadRunner}
    steps: [{run: ${native}}]
  lint:
    steps: [{run: ${other}}]
`;
  const before = fixture('wheels', 'native', 'lint');
  for (const [after, darwinWheels, macos] of [
    [fixture('wheels', 'native', 'changed'), false, false],
    [fixture('changed', 'native', 'lint'), true, false],
    [fixture('wheels', 'changed', 'lint'), false, true],
    [fixture('wheels', 'native', 'lint', {wheelRunner: 'macos-14'}), true, false],
    [fixture('wheels', 'native', 'lint', {workloadRunner: 'macos-14'}), false, true],
    [null, true, true],
  ] as const) {
    const changed = readChanges({pull_request: {base: {sha: base}}}, args => {
      if (args[0] === 'rev-parse') return head;
      if (args.includes('--name-only')) return path + '\0';
      if (args.includes('--unified=0')) return '+ fixture';
      assert.equal(args[0], 'show');
      if (args[1] === `${base}:${path}`) return before;
      assert.equal(args[1], `${head}:${path}`);
      if (after === null) throw new Error('unavailable');
      return after;
    });
    const selection = validateSelection(selectTargets(changed.paths, changed));
    assert.equal(selection.darwinWheels, darwinWheels);
    assert.equal(selection.macos, macos);
  }
});

test('a wheel aggregate requires each selected same-source platform result and selected Mac workload', () => {
  const ordinary = selectTargets(['src/source_frontend/lower.mbt']);
  const affected = selectTargets(['toolchain.json']);
  for (const selection of [ordinary, affected]) {
    const needs = results(selection);
    verifyGate(plan(selection), needs, context);
    for (const {platform} of pythonWheelMatrix(selection).include) {
      for (const wrong of [undefined, 'failure', 'cancelled', 'skipped', 'a'.repeat(40)]) {
        const rejected = structuredClone(needs);
        Object.assign(rejected['python-wheels']!.outputs!, {[platform]: wrong});
        assert.throws(() => verifyGate(plan(selection), rejected, context), new RegExp(platform));
      }
    }
    if (!selection.darwinWheels) {
      const unexpected = structuredClone(needs);
      unexpected['python-wheels']!.outputs!['darwin-arm64'] = head;
      assert.throws(() => verifyGate(plan(selection), unexpected, context), /darwin-arm64/u);
    }
    for (const result of ['failure', 'cancelled', undefined, selection.macos ? 'skipped' : 'success']) {
      assert.throws(() => verifyGate(plan(selection), {...needs, 'native-macos': {result}}, context), /native-macos/u);
    }
  }
});

test('paired Python wheels require the exact shared artifact before installation', () => {
  const shared = jobs['python-shared-wheels'];
  const consumers = jobs['python-wheels'];
  const verify = consumers.steps.find(step => step.name === 'Require the shared wheel producer from this source and attempt');
  const download = consumers.steps.find(step => step.name === 'Download the shared wheels from this attempt');
  const accept = consumers.steps.find(step => step.id === 'python-normal-cohort');
  assert(verify?.run && download && accept?.run);
  assert(consumers.steps.indexOf(verify) < consumers.steps.indexOf(download));
  assert(consumers.steps.indexOf(download) < consumers.steps.indexOf(accept));
  assert.equal(download.with['artifact-ids'], '${{ needs.python-shared-wheels.outputs.artifact-id }}');
  assert.equal(shared.outputs['artifact-id'], '${{ steps.shared-cohort.outputs.artifact-id }}');
  assert.equal(shared.outputs['artifact-origin'], '${{ steps.shared-origin.outputs.binding }}');
  assert(accept.run.includes('--runtime-preparation "$runtime" --shared-wheels "$RUNNER_TEMP/python-shared-download"'));
  assert(accept.run.includes('--model-crypto-preparation "$RUNNER_TEMP/python-model-crypto/component"'));
  const env = { GITHUB_SHA: head, GITHUB_RUN_ID: '717', GITHUB_RUN_ATTEMPT: '2',
    SHARED_ORIGIN: head + ':717:2', SHARED_ARTIFACT_ID: '221', SHARED_ARTIFACT_DIGEST: 'c'.repeat(64) };
  const verifyScript = verify.run;
  const invoke = (overrides: NodeJS.ProcessEnv) => spawnSync('/bin/bash', ['-eu', '-c', verifyScript], {
    env: { ...env, ...overrides }, encoding: 'utf8', timeout: 5000,
  });
  assert.equal(invoke({}).status, 0);
  for (const overrides of [{ SHARED_ORIGIN: head + ':717:1' }, { SHARED_ORIGIN: head + ':718:2' },
    { SHARED_ORIGIN: 'a'.repeat(40) + ':717:2' }, { SHARED_ARTIFACT_ID: '' }, { SHARED_ARTIFACT_ID: '1,2' },
    { SHARED_ARTIFACT_DIGEST: 'c'.repeat(63) }])
    assert.equal(invoke(overrides).status, 1);
  const crypto = selectTargets(['scripts/prepare-python-model-crypto.py'], { draft: false });
  assert.equal(crypto.darwinWheels, true);
  assert.equal(pythonWheelAcceptanceRequired(selectTargets(['scripts/prepare-python-model-crypto.py'], { draft: true })), true);
});
test('the paired Python release requires File and signed Mock in its original installation', () => {
  const { steps } = jobs['python-wheels'];
  const business = steps.find(step => step.id === 'python-file-mock-acceptance');
  const installed = steps.find(step => step.id === 'python-normal-cohort');
  const minimum = steps.find(step => step.id === 'python-minimum');
  const gate = steps.find(step => step.id === 'wheel-acceptance');
  const archive = steps.find(step => step.name === 'Preserve wheel acceptance and step timing diagnostics');
  assert(installed && business?.run && minimum && gate?.if && archive);
  assert(steps.indexOf(installed) < steps.indexOf(business) && steps.indexOf(business) < steps.indexOf(minimum));
  assert.equal(business.if, "${{ success() && steps.python-normal-cohort.outcome == 'success' && needs.select-targets.outputs.python_wheel_pair == 'true' }}");
  assert.equal(business.env.WHEEL_PLATFORM, '${{ matrix.platform }}');
  assert.match(business.run, /scripts\/ci-python-file-mock[.]py --source "\$GITHUB_SHA"/u);
  assert.match(business.run, /--platform "\$WHEEL_PLATFORM" --producer "\$RUNNER_TEMP\/python-wheel-acceptance"/u);
  assert.match(gate.if, /python_wheel_pair == 'false' \|\| steps[.]python-file-mock-acceptance[.]outcome == 'success'/u);
  assert(archive.with.path.includes('/python-wheel-acceptance/file-mock/**/*.json'));
  assert(!archive.with.path.includes('/python-wheel-acceptance/file-mock/**\n'));
});
test('the versioned Python draft prepares Linux only and Ready binds both platform acceptance results', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-ci-python-release-version-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const git = (args: readonly string[]) => {
    const result = spawnSync('git', args, { cwd: root, encoding: 'utf8', timeout: 5000 });
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim();
  };
  git(['init', '--quiet']);
  function choose(version: string) {
    writeFileSync(join(root, 'package.json'), JSON.stringify({ version }));
    git(['add', 'package.json']);
    git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
      '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'Select fixture version']);
    return git(['rev-parse', 'HEAD']);
  }
  const base = choose('0.0.1');
  const revision = choose('0.0.3');
  // A worktree-only value or unrelated environment flag cannot select the older mode.
  writeFileSync(join(root, 'package.json'), JSON.stringify({ version: '0.0.1' }));
  const output = join(root, 'output'), event = join(root, 'event.json');
  const script = fileURLToPath(new URL('./ci-targets.mjs', import.meta.url));
  function invoke(command: readonly string[], extra: NodeJS.ProcessEnv = {}) {
    return spawnSync(process.execPath, [script, ...command], { cwd: root, encoding: 'utf8', timeout: 10000,
      env: { ...process.env, GITHUB_SHA: revision, GITHUB_EVENT_NAME: 'pull_request', GITHUB_REF: 'refs/pull/1/merge',
        GITHUB_EVENT_PATH: event, GITHUB_OUTPUT: output, GITHUB_STEP_SUMMARY: '', CI_PLAN_PATH: '', RESULTS_PATH: '',
        PYTHON_PACKAGE_VERSION: '0.0.1', ...extra },
    });
  }
  for (const draft of [true, false]) {
    const action = draft ? 'synchronize' : 'ready_for_review';
    writeFileSync(event, JSON.stringify({ action, pull_request: { draft, base: { sha: base } } }));
    writeFileSync(output, '');
    const selected = invoke([]);
    assert.equal(selected.status, 0, selected.stderr);
    const published = Object.fromEntries(readFileSync(output, 'utf8').trimEnd().split('\n')
      .map(row => [row.slice(0, row.indexOf('=')), row.slice(row.indexOf('=') + 1)]));
    assert.equal(published.python_runtime_only, String(draft));
    assert.equal(published.python_wheel_pair, String(!draft));
    const value: CiPlan = JSON.parse(published.plan);
    assert.equal(value.sourceRevision, revision);
    assert.equal(value.selection.darwinWheels, false, 'the ordinary version-only diff does not require Darwin by path');
    assert.equal(pythonWheelPreparationOnly(value.selection, '0.0.3'), draft);
    assert.equal(pythonWheelPreparationOnly(value.selection, '0.0.3-rc.1'), draft);
    assert.equal(pythonWheelPreparationOnly(value.selection, '0.0.1'), false);
    const matrix: ReturnType<typeof pythonWheelMatrix> = JSON.parse(published.python_wheel_matrix);
    assert.deepEqual(matrix.include.map(row => row.platform), draft ? ['linux-x64'] : ['linux-x64', 'darwin-arm64']);
    const needs = results(value.selection);
    const receipt: Record<string, string> = draft ? { 'linux-prepared': revision } : { 'linux-x64': revision, 'darwin-arm64': revision };
    const verify = (outputs: Record<string, string>, overrides: NodeJS.ProcessEnv = {}) => invoke(['gate'], { CI_PLAN: published.plan,
      RESULTS: JSON.stringify({ ...needs, 'python-wheels': { result: 'success', outputs } }), ...overrides });
    const good = verify(receipt);
    assert.equal(good.status, 0, good.stderr);
    assert.equal(verify({}).status, 1);
    assert.equal(verify(receipt, { GITHUB_SHA: base }).status, 1);
    if (draft) {
      assert.match(good.stdout, /Draft preparation passed/u);
      assert.match(verify({ 'linux-prepared': base }).stderr, /missing, foreign or unexpected preparation result/u);
      assert.match(verify({ ...receipt, 'linux-x64': revision }).stderr, /missing, foreign or unexpected acceptance result/u);
    }
    else {
      assert.match(verify({ 'linux-x64': revision }).stderr, /darwin-arm64.*missing, foreign/u);
      assert.match(verify({ ...receipt, 'darwin-arm64': base }).stderr, /darwin-arm64.*missing, foreign/u);
      assert.match(verify({ ...receipt, 'linux-prepared': revision }).stderr, /missing, foreign or unexpected preparation result/u);
    }
  }
});
test('versioned Draft preparation invokes the Linux component producer without wheel acceptance', t => {
  const job = jobs['python-wheels'];
  const prepare = job.steps.find(step => step.id === 'python-draft-preparation');
  const accept = job.steps.find(step => step.id === 'python-normal-cohort');
  const diagnostics = job.steps.find(step => step.name === 'Preserve the versioned Draft runtime preparation diagnostics');
  const release = job.steps.find(step => step.name === 'Preserve wheel acceptance and step timing diagnostics');
  assert(prepare?.run && accept && diagnostics && release);
  assert.equal(prepare.if, "${{ needs.select-targets.outputs.python_runtime_only == 'true' }}");
  assert.equal(accept.if, "${{ needs.select-targets.outputs.python_runtime_only != 'true' }}");
  assert.equal(job.outputs['linux-prepared'], '${{ steps.python-draft-preparation.outputs.linux-prepared }}');
  assert.match(diagnostics.with.name, /^python-wheel-preparation-linux-x64-/u);
  assert(!diagnostics.with.path.includes('cohort') && !diagnostics.with.path.includes('.whl'));
  assert.equal(diagnostics.if, "${{ always() && needs.select-targets.outputs.python_runtime_only == 'true' }}");
  assert.equal(release.if, "${{ always() && needs.select-targets.outputs.python_runtime_only != 'true' }}");
  const root = mkdtempSync(join(tmpdir(), 'actql-ci-python-preparation-command-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const python = join(root, 'python3'), output = join(root, 'output'), args = join(root, 'arguments');
  writeFileSync(python, '#!/bin/sh\nprintf "%s\\n" "$@" > "$ARGUMENTS"\nexit "$CHILD_STATUS"\n');
  chmodSync(python, 0o755);
  const preparationScript = prepare.run;
  const run = (platform: string, status: number) => spawnSync('/bin/bash', ['-e', '-c', preparationScript], { encoding: 'utf8',
    env: { PATH: root + ':/usr/bin:/bin', RUNNER_TEMP: root, GITHUB_SHA: head, WHEEL_PLATFORM: platform,
      GITHUB_OUTPUT: output, ARGUMENTS: args, CHILD_STATUS: String(status) }, timeout: 10000 });
  const selected = run('linux-x64', 0);
  assert.equal(selected.status, 0, selected.stderr);
  assert.deepEqual(readFileSync(args, 'utf8').trimEnd().split('\n'), [
    '-B', 'scripts/ci-python-wheels.py', '--source', head, '--destination', join(root, 'python-wheel-preparation'),
    '--prepare-runtime-only', '--model-crypto-preparation', join(root, 'python-model-crypto/component'),
  ]);
  assert.equal(readFileSync(output, 'utf8'), `linux-prepared=${head}\n`);
  writeFileSync(output, '');
  assert.equal(run('darwin-arm64', 0).status, 1);
  assert.equal(run('linux-x64', 7).status, 7);
  assert.equal(readFileSync(output, 'utf8'), '');
});

test('normal Python wheels are mandatory for full profiles independently of optional native macOS', t => {
  const job = jobs['python-wheels'];
  assert.equal(job['runs-on'], '${{ matrix.runner }}');
  assert.deepEqual(job.needs, ['select-targets', 'python-shared-wheels']);
  const ordinaryNeeds = pythonWheelWorkflowNeeds(selectTargets(['src/source_frontend/lower.mbt']));
  assert.equal(scheduled('python-wheels', {...ordinaryNeeds, lint: {result: 'success'}, 'core-js': {result: 'success'}}), true);
  const platformAdmission = job.steps.find(step => step.env?.EXPECTED_SYSTEM);
  const portable = job.steps.filter(step => step.run?.includes('scripts/prepare-python-model-crypto.py'));
  const wheel = job.steps.find(step => step.id === 'python-normal-cohort');
  assert(platformAdmission && portable.length === 1 && wheel);
  assert(job.steps.indexOf(platformAdmission) < job.steps.indexOf(portable[0]));
  assert(job.steps.indexOf(portable[0]) < job.steps.indexOf(wheel));
  assert(portable[0].if?.includes("python_wheel_pair != 'true'"));
  assert(wheel.if?.includes("python_runtime_only != 'true'"));
  for (const step of [...portable, wheel]) assert.equal(step['continue-on-error'], undefined);
  const root = mkdtempSync(join(tmpdir(), 'python-wheel-normal-recipe-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const python = join(root, 'python3');
  writeFileSync(python, '#!/bin/sh\nprintf "%s\\0" "$@"\n');
  chmodSync(python, 0o755);
  const wheelRoot = join(root, 'original wheel platform');
  const cryptoRoot = join(wheelRoot, 'python-model-crypto');
  const run = (step: WorkflowStep) => {
    assert(step.run);
    const result = spawnSync('/bin/bash', ['-eu', '-c', step.run], {
      env: {...process.env, PATH: root + ':' + process.env.PATH, RUNNER_TEMP: wheelRoot, GITHUB_SHA: head,
        PAIRED_PYTHON_WHEELS: 'false'},
      encoding: 'utf8', timeout: 5000,
    });
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.split('\0').slice(0, -1);
  };
  assert.deepEqual(run(portable[0]), ['-B', 'scripts/prepare-python-model-crypto.py',
    '--source', head, '--destination', cryptoRoot]);
  assert.deepEqual(run(wheel), ['-B', 'scripts/ci-python-wheels.py', '--source', head,
    '--destination', join(wheelRoot, 'python-wheel-acceptance'),
    '--model-crypto-preparation', join(cryptoRoot, 'component')]);
  assert(jobs.lint.steps.some(step => step.run === 'python3 -B scripts/test_ci_python_wheels.py'));
  const selection = selectTargets(['README.md'], {event: 'workflow_dispatch', mainIntegration: true, nativeMacos: false});
  assert.deepEqual(pythonWheelMatrix(selection).include.map(row => row.platform).sort(), ['darwin-arm64', 'linux-x64']);
  for (const platform of ['darwin-arm64', 'linux-x64']) {
    const needs = results(selection);
    delete needs['python-wheels']!.outputs![platform];
    assert.throws(() => verifyGate(plan(selection), needs, {...context, event: 'workflow_dispatch'}), new RegExp(platform));
  }
  for (const result of ['failure', 'cancelled', 'skipped']) {
    const needs = results(selection); needs['python-wheels']!.result = result;
    assert.throws(() => verifyGate(plan(selection), needs, {...context, event: 'workflow_dispatch'}), /python-wheels/);
  }
});

test('Python wheel overlap requires successful Source admission and cannot clear final validation failures', () => {
  const needs = pythonWheelWorkflowNeeds(selectTargets(['src/source_frontend/lower.mbt']));
  const selected = needs['select-targets'].outputs;
  for (const result of ['success', 'failure', 'cancelled', 'skipped', undefined]) {
    // Even retained selection outputs cannot authorize work after admission
    // failed. Independent lint/Core outcomes are not wheel build inputs.
    assert.equal(scheduled('python-wheels', {...needs, 'select-targets': {result, outputs: selected},
      lint: {result: 'failure'}, 'core-js': {result: 'cancelled'}}), result === 'success');
  }
  for (const flag of ['false', '', undefined])
    assert.equal(scheduled('python-wheels', {...needs, 'select-targets': {
      result: 'success', outputs: Object.assign({...selected}, {python_wheels: flag}) as Record<string, string>}}), false);
  assert.equal(scheduled('python-wheels', needs, {}, true), false);
  for (const inputs of [{performance_matrix: true}, {packed_query_evidence_probe: true}])
    assert.equal(scheduled('python-wheels', needs, inputs), false);
  const selection = selectTargets(['README.md'], {event: 'workflow_dispatch', mainIntegration: true, nativeMacos: false});
  for (const name of ['select-targets', 'preflight', 'lint', 'core', 'python-wheels'])
    for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
      const actual = results(selection); actual[name] = {result};
      assert.throws(() => verifyGate(plan(selection), actual, {...context, event: 'workflow_dispatch'}));
    }
});

test('normal wheel platforms reject foreign machines and keep independent same-platform artifacts', t => {
  const job = jobs['python-wheels'];
  assert.equal(job.strategy['fail-fast'], false);
  assert.equal(job.strategy.matrix, '${{ fromJSON(needs.select-targets.outputs.python_wheel_matrix) }}');
  const platforms = pythonWheelMatrix(selectTargets([], {event: 'push'})).include;
  assert.deepEqual(platforms.map(row => row.platform).sort(), ['darwin-arm64', 'linux-x64']);
  const expected = {'darwin-arm64': ['macos-15', 'Darwin', 'arm64'],
    'linux-x64': ['ubuntu-24.04', 'Linux', 'x86_64']};
  const admission = job.steps.find(step => step.env?.EXPECTED_SYSTEM);
  assert(admission);
  assert.equal(admission.env.EXPECTED_SYSTEM, '${{ matrix.system }}');
  assert.equal(admission.env.EXPECTED_ARCHITECTURE, '${{ matrix.architecture }}');
  const producer = job.steps.find(step => step.id === 'python-normal-cohort');
  assert(job.steps.indexOf(admission) < job.steps.indexOf(producer!));
  const root = mkdtempSync(join(tmpdir(), 'python-wheel-platform-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  writeFileSync(join(root, 'uname'), '#!/bin/sh\ncase "$1" in\n-s) printf "%s\\n" "$OBSERVED_SYSTEM";;\n-m) printf "%s\\n" "$OBSERVED_ARCHITECTURE";;\n*) exit 1;;\nesac\n');
  chmodSync(join(root, 'uname'), 0o755);
  const cwd = fileURLToPath(new URL('../', import.meta.url));
  const revision = spawnSync('git', ['rev-parse', 'HEAD'], {cwd, encoding: 'utf8', timeout: 5000});
  assert.equal(revision.status, 0, revision.stderr);
  for (const row of platforms) {
    assert.deepEqual([row.runner, row.system, row.architecture], expected[row.platform]);
    const invoke = (overrides: NodeJS.ProcessEnv): SpawnSyncReturns<string> => spawnSync('/bin/bash', ['-eu', '-c', admission.run!], {
      cwd, encoding: 'utf8', timeout: 5000, env: {...process.env, PATH: root + ':' + process.env.PATH,
        EXPECTED_SYSTEM: row.system, EXPECTED_ARCHITECTURE: row.architecture,
        OBSERVED_SYSTEM: row.system, OBSERVED_ARCHITECTURE: row.architecture,
        GITHUB_SHA: revision.stdout.trim(), ...overrides}});
    const actual = invoke({}); assert.equal(actual.status, 0, actual.stderr);
    for (const overrides of [{OBSERVED_SYSTEM: 'foreign'}, {OBSERVED_ARCHITECTURE: 'foreign'},
      {GITHUB_SHA: '0'.repeat(40)}]) assert.notEqual(invoke(overrides).status, 0);
  }
  const receipt = job.steps.find(step => step.id === 'wheel-acceptance');
  for (const id of ['python-normal-cohort', 'python-minimum-acceptance', 'python-latest-acceptance']) {
    const step = job.steps.find(candidate => candidate.id === id);
    assert(step && job.steps.indexOf(step) < job.steps.indexOf(receipt!));
    assert(receipt!.if!.includes(`steps.${id}.outcome == 'success'`), id);
  }
  for (const {platform} of platforms) {
    const output = join(root, platform);
    const result = spawnSync('/bin/bash', ['-eu', '-c', receipt!.run!], {cwd,
      env: {WHEEL_PLATFORM: platform, GITHUB_SHA: revision.stdout.trim(), GITHUB_OUTPUT: output}});
    assert.equal(result.status, 0, result.stderr?.toString());
    assert.equal(readFileSync(output, 'utf8'), `${platform}=${revision.stdout.trim()}\n`);
    assert.equal(job.outputs[platform], '${{ steps.wheel-acceptance.outputs.' + platform + ' }}');
  }
  const retention = job.steps.find(step => step.name === 'Preserve wheel acceptance and step timing diagnostics');
  assert.equal(retention!.if, "${{ always() && needs.select-targets.outputs.python_runtime_only != 'true' }}");
  assert(retention!.with.name.includes('${{ matrix.platform }}'));
  assert(retention!.with.name.includes('${{ github.run_id }}'));
  assert(retention!.with.name.includes('${{ github.run_attempt }}'));
});

test('Python original observation fixture selects its same-source wheel consumer on draft', () => {
  for (const path of ['scripts/fixtures/python-local-submission-observation-abi.py',
    'scripts/fixtures/python-local-public-cancellation-abi.py',
    'scripts/fixtures/python-local-saved-state-abi.py',
    'scripts/fixtures/python-local-public-success-abi.py',
    'scripts/fixtures/python_local_task_drive_trace.py']) {
    readFileSync(new URL('../' + path, import.meta.url));
    const selection = selectTargets([path], {draft: true});
    assert.equal(pythonWheelAcceptanceRequired(selection), true);
    for (const outcome of ['failure', 'cancelled', 'skipped']) {
      const needs = results(selection);
      needs['python-wheels']!.result = outcome;
      assert.throws(() => verifyGate(plan(selection), needs, context), /python-wheels/);
    }
  }
});

test('Draft normal Python and CI changes automatically select real wheel acceptance without Ready', () => {
  for (const path of ['.github/workflows/ci.yml', '.github/actions/setup-toolchain/action.yml',
    'scripts/ci-targets.mjs', 'scripts/ci-preflight.mts', 'scripts/ci-focused-tests.mts',
    'scripts/setup-moonbit.mjs', 'scripts/setup-moonbit.mts',
    'scripts/ci-python-wheels.py', 'scripts/test_ci_python_wheels.py',
    'scripts/ci-python-file-mock.py', 'scripts/prepare-python-model-crypto.py',
    'scripts/fixtures/python-file-mock-acceptance/originals.json',
    'scripts/ci-supported-python.py', 'scripts/test_ci_supported_python.py',
    'scripts/fixtures/ci-python-installed-audit.py', 'scripts/fixtures/ci-python-installed-health.py',
    'scripts/fixtures/ci-python-installed-run.py',
    'scripts/fixtures/python-product-installed.py', 'scripts/fixtures/python-local-duckdb-physical.py',
    'scripts/build-python-product-wheels.py', 'scripts/produce-python-local-runtime.py',
    'scripts/compile-python-local-image.py', 'scripts/prepare-python-local-runtime.py',
    'scripts/python_release_cohort.py', 'scripts/python_interface_inventory.py',
    'scripts/generate-local-wasm-abi.py', 'scripts/release-version.mjs', 'scripts/release-version.mts',
    'toolchain.json', 'moon.mod', 'package.json', 'package-lock.json',
    'packages/python-sdk/src/example.py', 'packages/python-product/pyproject.toml',
    'packages/python-local-runtime/new.py']) {
    const selection = selectTargets([path], {draft: true});
    assert.equal(pythonWheelAcceptanceRequired(selection), true, path);
    assert.equal(scheduled('python-wheels', {...pythonWheelWorkflowNeeds(selection),
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}}), true);
    assert.throws(() => verifyGate(plan(selection), results(selection), {...context, draft: true}), /awaiting ready_for_review/);
    for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
      const needs = results(selection); needs['python-wheels']!.result = result;
      assert.throws(() => verifyGate(plan(selection), needs, {...context, draft: true}), /python-wheels: expected success/);
    }
  }
  for (const path of ['README.md', 'docs/development.md', 'src/source_span/span.mbt',
    'packages/node-sdk/index.mjs', 'scripts/unrelated.mjs', 'packages/python-sdk-other/test.py']) {
    assert.equal(pythonWheelAcceptanceRequired(selectTargets([path], {draft: true})), false, path);
  }
  for (const paths of [[], null, ['../invalid']]) {
    assert.equal(pythonWheelAcceptanceRequired(selectTargets(paths, {draft: true})), true);
  }
  assert.equal(pythonWheelAcceptanceRequired(maintenanceSelection(['docs/development.md'])), false);
});

test('deleted or renamed Python inputs remain in the tested merge diff and select acceptance', () => {
  for (const paths of [['scripts/ci-python-wheels.py'],
    ['scripts/ci-python-wheels.py', 'scripts/renamed-wheel-acceptance.py'],
    ['scripts/old.py', 'packages/python-sdk/new.py']]) {
    const git = (args: readonly string[]) => {
      if (args[0] === 'rev-parse') return head;
      assert(args.includes('--no-renames'));
      return args.includes('--name-only') ? paths.join('\0') + '\0' : '-deleted old input\n+new input\n';
    };
    const changed = readChanges({pull_request: {base: {sha: 'a'.repeat(40)}}}, git);
    assert.deepEqual(changed.paths, paths);
    assert.equal(pythonWheelAcceptanceRequired(selectTargets(changed.paths, {draft: true})), true);
  }
});

test('a pull request runs the differential for an input of its workspace only', async () => {
  const {snapshotDirectories, snapshotFiles} = await import('../proofs/relation-pipeline/inventory.mjs');
  // The run's own source snapshot, with each emitted member's authored source.
  const snapshot = [...snapshotDirectories.map(root => `${root}/new-input`), ...snapshotFiles,
    ...snapshotFiles.filter(path => /\.[mc]js$/u.test(path)).map(path => path.replace(/js$/u, 'ts'))];
  // Modules outside `proofs` that the two runner entries and the Lean setup import.
  const imported = new Set<string>(), pending = ['proofs/relation-pipeline/run.mts',
    'proofs/relation-pipeline/capacity/run.mts', 'proofs/bounded-session/setup-lean.mts'];
  for (let module = pending.pop(); module; module = pending.pop()) {
    if (imported.has(module)) continue;
    imported.add(module);
    const source = readFileSync(new URL('../' + module, import.meta.url), 'utf8');
    for (const [, specifier] of source.matchAll(/(?:\bfrom\s*|\bimport\s*\(?\s*)['"](\.{1,2}\/[^'"]+)['"]/gu)) {
      pending.push(join(dirname(module), specifier).replace(/\.mjs$/u, '.mts').replace(/\.cjs$/u, '.cts'));
    }
  }
  const outside = [...imported].filter(path => !path.startsWith('proofs/'));
  assert(imported.size > 20 && outside.length > 0);
  for (const path of [...snapshot, ...outside,
    'src/execution_relation/bounded_index_sort.mbt', 'src/bounded_execution/session.mbt',
    'src/physical_resources/ledger.mbt', 'src/query_integration/moon.pkg', 'src/connectors/local/managed_provider.mbt',
    'vendor/duckdb/1.4.3/duckdb.h', 'proofs/relation-pipeline/run.mts', 'proofs/relation-pipeline/harness.mbt',
    'proofs/relation-pipeline/capacity/census.json', 'proofs/bounded-session/setup-lean.mts', 'proofs/README.md',
    'toolchain.json', 'moon.mod', 'tsconfig.tooling.json',
    '.github/workflows/ci.yml', '.github/actions/setup-toolchain/action.yml',
    '.github/actions/typescript-emit-cache/action.yml', 'scripts/ci-targets.mts']) {
    assert.equal(differentialInput(path), true, path);
    const selection = selectTargets([path]);
    assert.equal(selection.profile, path.startsWith('proofs/') ? 'tooling' : 'full', path);
    assert.equal(deepProofRequired(selection), true, path);
    assert.equal(deepProofRequired(selectTargets(['adapters/store-local/new-owner.mts', path])), true, path);
  }
  for (const path of ['README.md', 'LICENSE', 'CONTRIBUTING.md', 'docs/guides/node.md', 'docs/spec/values.md',
    'adapters/store-local/new-owner.mts', 'adapters/host-node/infer-original-installation.mts',
    'adapters/connectors/duckdb/node/test/standard-host.test.mjs', 'adapters/workers/wrangler.toml',
    'packages/sdk/resource-control.mts', 'packages/sdk/tsconfig.json',
    'packages/python-sdk/src/actql_sdk/_local_core.py', 'scripts/new-tool.mts', 'scripts/owned-scratch.test.mts',
    'scripts/fixtures/node-wait-cpu.actor.mts', 'spec/contracts/example.json', 'portability/corpus/bound-join.json',
    'benchmarks/retained-results/fixtures.mts', 'examples/sheets/acceptance.mts',
    '.github/workflows/release-candidate.yml', 'unknown/config']) {
    assert.equal(differentialInput(path), false, path);
    const selection = selectTargets([path]);
    assert.equal(selection.profile, 'full', path);
    assert.equal(deepProofRequired(selection), false, path);
    // Narrowing the differential leaves the remaining proof and runtime owners required.
    for (const name of ['proof-checks', 'core', 'host', 'client', 'native']) {
      assert.equal(gateJobRequired(selection, name), true, `${path}/${name}`);
    }
  }
});

test('scheduled, manual, main and unknown changes always run the differential', () => {
  for (const event of ['schedule', 'workflow_dispatch', 'push']) for (const paths of [[], ['README.md'],
    ['adapters/store-local/new-owner.mts'], ['src/execution_relation/bounded_index_sort.mbt']]) {
    const selection = selectTargets(paths, {event});
    assert.equal(selection.profile, 'full');
    assert.equal(deepProofRequired(selection), true, `${event}/${paths}`);
    assert.equal(gateJobRequired(selection, 'pipeline-differential'), true);
  }
  assert.equal(deepProofRequired(selectTargets(['README.md'], {event: 'workflow_dispatch', mainIntegration: true})), true);
  assert.equal(deepProofRequired(selectTargets(['README.md'], {failure: 'unavailable'})), true);
  assert.equal(deepProofRequired(selectTargets([])), true);
  // Profiles without proof owners never select it.
  assert.equal(deepProofRequired(selectTargets(['src/execution_relation/bounded_index_sort.mbt'], {draft: true})), false);
});

test('the aggregate requires a selected differential to succeed and an unselected one to be skipped', () => {
  for (const [event, path, deep] of [
    ['pull_request', 'src/execution_relation/bounded_index_sort.mbt', true],
    ['pull_request', 'vendor/duckdb/1.4.3/duckdb.h', true],
    ['pull_request', 'adapters/host-node/infer-original-installation.mts', false],
    ['pull_request', 'README.md', false],
    ['schedule', 'README.md', true],
    ['workflow_dispatch', 'README.md', true],
  ] as const) {
    const selection = selectTargets([path], {event});
    assert.equal(deepProofRequired(selection), deep, `${event}/${path}`);
    const needs = results(selection), name = 'pipeline-differential';
    assert.equal(needs[name]!.result, deep ? 'success' : 'skipped');
    const lines = verifyGate(plan(selection), needs, {...context, event});
    assert(lines.some(line => line.startsWith(`${deep ? 'PASS' : 'NOT APPLICABLE'} ${name}:`)));
    for (const wrong of ['success', 'skipped', 'failure', 'cancelled', undefined].filter(value => value !== needs[name]!.result)) {
      assert.throws(() => verifyGate(plan(selection), {...needs, [name]: {result: wrong}}, {...context, event}),
        /pipeline-differential/u, `${event}/${path}/${wrong}`);
    }
    const published = {'select-targets': {outputs: {profile: 'full', deep_proofs: String(deep)}}};
    assert.equal(scheduled(name, published), deep, `${event}/${path}`);
  }
});

const toolingJobs = ['select-targets', 'preflight', 'lint', 'spec', 'proof-checks', 'pipeline-differential'];

test('a pull request confined to the proof tooling runs admission, lint, specification and proof jobs only', () => {
  assert.deepEqual(toolingRoots, ['proofs/']);
  for (const paths of [['proofs/relation-pipeline/corpus.mts'], ['proofs/relation-pipeline/harness.mbt'],
    ['proofs/bounded-session/Session.lean'], ['proofs/relation-pipeline/README.md'],
    ['proofs/relation-pipeline/capacity/census.json'], ['proofs/relation-pipeline/capacity/backing/probe/layout_stub.c'],
    ['proofs/relation-pipeline/capacity/backing/probe/moon.pkg'], ['proofs/new-model/check.mts'],
    ['proofs/relation-chain/check.mts', 'proofs/relation-chain/mutations.mts', 'proofs/README.md']]) {
    for (const options of [{}, {draft: false}, {draft: false, targetSensitiveDiff: true}]) {
      const selection = validateSelection(selectTargets(paths, options));
      assert.equal(selection.profile, 'tooling', String(paths));
      assert.deepEqual(selection.targets, ['js']);
      assert.equal(selection.macos, false);
      assert.equal(selection.darwinWheels, false);
      assert.equal(deepProofRequired(selection), true);
      assert.equal(pythonWheelAcceptanceRequired(selection), false);
      assert.deepEqual(gateJobs.filter(name => gateJobRequired(selection, name)).sort(), [...toolingJobs].sort());
      const needs = results(selection);
      const lines = verifyGate(plan(selection), needs, context);
      assert.equal(lines.filter(line => line.startsWith('PASS ')).length, toolingJobs.length);
      // A failed or skipped required job, or an executed product family, is never accepted.
      for (const name of gateJobs) {
        for (const wrong of ['success', 'skipped', 'failure', 'cancelled', undefined].filter(value => value !== needs[name]!.result)) {
          assert.throws(() => verifyGate(plan(selection), {...needs, [name]: {result: wrong}}, context), `${name}/${wrong}`);
        }
      }
    }
  }
});

test('every change outside the proof tooling keeps the complete selection', () => {
  const proof = 'proofs/relation-pipeline/corpus.mts';
  for (const other of [
    // Product, build and release inputs.
    'src/execution_relation/bounded_index_sort.mbt', 'packages/sdk/index.mts', 'adapters/host-node/compile-cache.mts',
    'spec/contracts/example.json', 'portability/corpus/bound-join.json', 'release/policy.json', 'vendor/duckdb/1.4.3/duckdb.h',
    'package.json', 'package-lock.json', 'toolchain.json', 'moon.mod', 'tsconfig.tooling.json',
    // Workflows, actions, the selector and the local check entry.
    '.github/workflows/ci.yml', '.github/workflows/release-candidate.yml', '.github/actions/setup-toolchain/action.yml',
    'scripts/ci-targets.mts', 'scripts/local-checks.mts', 'scripts/local-checks-policy.mts',
    // Scripts are pack inputs; their tests and fixtures run in product jobs.
    'scripts/packed-client-packages.mts', 'scripts/new-tool.mts', 'scripts/packed-client-packages.test.mts',
    'scripts/fixtures/node-wait-cpu.actor.mts', 'scripts/fixtures/python-product-installed.py',
    // Prose, review data and benchmarks have runtime, packed or performance readers.
    'README.md', 'docs/guides/node.md', 'docs/spec/language.md', 'docs/reference/check-reasons.md',
    'docs/design/versioning.md', 'docs/reviews/fixtures/analytic-offset.expected.json', 'docs/reviews/report.md',
    'benchmarks/retained-results/fixtures.mts', 'benchmarks/retained-results/managed-boundary-model.md',
    'examples/sheets/acceptance.mts', 'packages/sdk/README.md', 'proofs-other/check.mts', 'unknown/config',
  ]) {
    assert.equal(selectTargets([other]).profile, 'full', other);
    for (const paths of [[proof, other], [other, proof]]) {
      const selection = validateSelection(selectTargets(paths));
      assert.equal(selection.profile, 'full', other);
      for (const name of ['core', 'host', 'client', 'native', 'proof-checks']) {
        assert.equal(gateJobRequired(selection, name), true, `${other}/${name}`);
      }
    }
  }
  // The exact reviewed inventories stay separate profiles and do not combine with it.
  assert.equal(maintenanceSelection(['docs/ci-client.md']).profile, 'documentation');
  assert.equal(maintenanceSelection(['scripts/ci-timing.mts']).profile, 'maintenance');
  assert.equal(selectTargets([proof, 'scripts/ci-timing.mts'],
    {maintenanceChanges: changes(['scripts/ci-timing.mts'])}).profile, 'full');
  // Draft preparation, other events and an unavailable diff are unchanged.
  assert.equal(selectTargets([proof], {draft: true}).profile, 'draft');
  for (const event of ['schedule', 'workflow_dispatch', 'push']) {
    const selection = selectTargets([proof], {event});
    assert.equal(selection.profile, 'full', event);
    assert.deepEqual(selection.targets, all);
  }
  assert.equal(selectTargets([proof], {failure: 'unavailable'}).profile, 'full');
  assert.equal(selectTargets([]).profile, 'full');
});

test('a tooling selection cannot name a path outside its roots or another event', () => {
  const selection = validateSelection(selectTargets(['proofs/relation-pipeline/corpus.mts']));
  for (const mutation of [{paths: ['proofs/relation-pipeline/corpus.mts', 'src/query/new-case.mbt']},
    {paths: ['scripts/new-tool.mts']}, {paths: []}, {event: 'schedule'}, {event: 'push'},
    {targets: all}, {macos: true}, {darwinWheels: true}]) {
    assert.throws(() => validateSelection({...selection, ...mutation}), JSON.stringify(mutation));
    assert.throws(() => verifyGate(plan({...selection, ...mutation} as Selection), results(selection), context));
  }
});

test('the workflow starts exactly the tooling jobs for the tooling profile', () => {
  // Every producer succeeded, so only the profile can keep a job from starting.
  const needs = (profile: string): GateNeeds => ({
    ...Object.fromEntries(Object.keys(jobs).map(name => [name, {result: 'success', outputs: {}}])),
    'select-targets': {result: 'success', outputs: {profile, deep_proofs: 'true',
      targets: '["js"]', macos: 'false', python_wheels: 'false', python_wheel_pair: 'false', python_runtime_only: 'false'}}});
  let product = 0;
  for (const [name, job] of Object.entries(jobs)) {
    if (!job.needs?.includes('select-targets') || !/^\$\{\{ .* \}\}$/u.test(job.if ?? '')) continue;
    if (!job.if.includes('needs.select-targets.outputs.profile')) continue;
    const started = scheduled(name, needs('tooling'));
    if (['proof-checks', 'pipeline-differential'].includes(name)) {
      assert.equal(started, true, name);
      assert.equal(scheduled(name, needs('full')), true, name);
      assert.equal(scheduled(name, needs('maintenance')), false, name);
    } else {
      assert.equal(Boolean(started), false, name);
      product += 1;
    }
  }
  assert(product >= 20, String(product));
  for (const name of ['preflight', 'lint', 'spec']) assert.equal(scheduled(name, needs('tooling')), true, name);
  assert.equal(scheduled('pipeline-differential', {'select-targets': {outputs: {profile: 'tooling', deep_proofs: 'false'}}}), false);
});

// A normal pack copies and compiles the proof modules that the compiler
// configuration lists. The emitted proof modules being exactly those is what
// keeps a proof-only change out of every product build.
test('the tooling roots reach product builds only through the listed compiler inputs', async () => {
  const {BUILD_INPUTS} = await import('./packed-client-packages.mjs');
  const root = fileURLToPath(new URL('../', import.meta.url));
  const {include}: {include: string[]} = JSON.parse(readFileSync(join(root, 'tsconfig.tooling.json'), 'utf8'));
  for (const tooling of toolingRoots) {
    for (const input of BUILD_INPUTS) assert(!input.startsWith(tooling) && !tooling.startsWith(input + '/'), input);
    const tracked = spawnSync('git', ['ls-files', '-z', '--', tooling], {cwd: root, encoding: 'utf8'});
    assert.equal(tracked.status, 0, tracked.stderr);
    const emitted = tracked.stdout.split('\0').filter(path => /(?<!\.d)\.[mc]ts$/u.test(path)
      && existsSync(join(root, path.replace(/ts$/u, 'js')))).sort();
    const listed = include.filter(path => path.startsWith(tooling)).sort();
    assert(listed.length > 0);
    assert.deepEqual(emitted, listed);
  }
});

test('shallow and deep aggregate expectations reject every wrong status, including cheap validation', () => {
  for (const event of ['pull_request', 'push', 'schedule', 'workflow_dispatch']) {
    for (const paths of [['README.md'], ['src/bounded_execution/session.mbt'], []]) {
      const selection = selectTargets(paths, {event});
      const env = {...context, event};
      assert.doesNotThrow(() => verifyGate(plan(selection), results(selection), env));
      for (const name of gateJobs) {
        const correct = gateJobRequired(selection, name) ? 'success' : 'skipped';
        for (const wrong of ['success', 'skipped', 'failure', 'cancelled', undefined].filter(value => value !== correct)) {
          const candidate = results(selection); candidate[name] = {result: wrong};
          assert.throws(() => verifyGate(plan(selection), candidate, env), `${event}/${name}/${wrong}`);
        }
      }
    }
  }
});

test('Scheduled main and Ready PR observations select the same existing package consumers as the aggregate', () => {
  const job = jobs['main-performance'];
  assert(gateJobs.includes('main-performance') && jobs.check.needs.includes('main-performance'));
  const cases = [
    selectTargets(['src/query/new-case.mbt'], {event: 'pull_request', draft: false}),
    selectTargets(['src/query/new-case.mbt'], {event: 'pull_request', draft: true}),
    maintenanceSelection(['scripts/operation-performance.mjs']),
    ...['push', 'schedule', 'workflow_dispatch'].map(event => selectTargets(['README.md'], {event})),
  ];
  for (const selection of cases) {
    const required = selection.event === 'schedule' || selection.event === 'pull_request' && selection.profile === 'full';
    const scheduled = runInNewContext(job.if.slice(3, -2).trim(), {
      inputs: {}, needs: {'select-targets': {outputs: {profile: selection.profile}}}, toJSON: JSON.stringify,
      github: {event_name: selection.event, ref: 'refs/heads/main', event: {
        repository: {visibility: 'public', private: false}, pull_request: {draft: selection.profile.startsWith('draft')},
      }},
    }, {timeout: 100});
    assert.equal(scheduled, required, `${selection.event}/${selection.profile}`);
    assert.equal(gateJobRequired(selection, 'main-performance'), required);
    const env = {...context, event: selection.event};
    if (selection.profile.startsWith('draft')) {
      assert.throws(() => verifyGate(plan(selection), results(selection), env), /Draft preparation is not merge verification/);
      continue;
    }
    assert.doesNotThrow(() => verifyGate(plan(selection), results(selection), env));
    for (const wrong of required ? ['failure', 'cancelled', 'skipped', undefined] : ['success']) {
      assert.throws(() => verifyGate(plan(selection),
        {...results(selection), 'main-performance': {result: wrong}}, env), /main-performance/);
    }
  }
  assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
});

test('record-only PR observations preserve private, Draft, lightweight and alternate-mode exclusions', () => {
  const runs = ({profile = 'full', draft = false, visibility = 'public', privateFlag = false as boolean | null,
    event = 'pull_request', ref = 'refs/heads/main', inputs = {}} = {}) => runInNewContext(
    jobs['main-performance'].if.slice(3, -2).trim(), {
      inputs, needs: {'select-targets': {outputs: {profile}}}, toJSON: JSON.stringify,
      github: {event_name: event, ref, event: {repository: {visibility, private: privateFlag}, pull_request: {draft}}},
    }, {timeout: 100});
  assert.equal(runs(), true);
  for (const profile of ['maintenance', 'focused-tests', 'draft', 'draft-focused'] as const) {
    assert.equal(runs({profile}), false, profile);
    assert.equal(gateJobRequired({event: 'pull_request', profile} as Selection, 'main-performance'), false, profile);
  }
  for (const options of [{draft: true}, {visibility: 'private', privateFlag: true},
    {privateFlag: null}, {event: 'workflow_dispatch'}, {event: 'push'},
    {event: 'schedule', ref: 'refs/heads/feature'},
    {inputs: {performance_matrix: true}}, {inputs: {packed_query_evidence_probe: true}}]) {
    assert.equal(runs(options), false, JSON.stringify(options));
  }
});

test('scheduled main health result is required by the same aggregate that schedules it', () => {
  assert(jobs.check.needs.includes('health-quick'));
  assert(gateJobs.includes('health-quick'));
  assert.equal(jobs['health-quick'].uses, './.github/workflows/health-monitor.yml');
  assert(jobs['health-quick'].needs.includes('select-targets'));
  assert(jobs['health-quick'].needs.includes('client-packages'));
  const runs = (event: string, ref = 'refs/heads/main', inputs = {}, outcomes: {admission?: string; producer?: string} = {admission: 'success', producer: 'success'}) => runInNewContext(
    jobs['health-quick'].if.slice(3, -3).replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`),
    {inputs, always: () => true, toJSON: JSON.stringify,
      needs: {'select-targets': {result: outcomes.admission, outputs: {profile: 'full'}}, 'client-packages': {result: outcomes.producer}},
      github: {event_name: event, ref, event: {repository: {visibility: 'public', private: false}}}});
  for (const event of ['push', 'pull_request', 'schedule', 'workflow_dispatch']) {
    const selection = selectTargets(['README.md'], {event});
    const required = event === 'schedule';
    assert.equal(runs(event), required, event);
    assert.equal(gateJobRequired(selection, 'health-quick'), required, event);
    const env = {...context, event};
    verifyGate(plan(selection), results(selection), env);
    for (const result of required ? ['failure', 'cancelled', 'skipped', undefined] : ['success']) {
      assert.throws(() => verifyGate(plan(selection),
        {...results(selection), 'health-quick': {result}}, env), /health-quick/);
    }
  }
  assert.equal(runs('schedule', 'refs/heads/feature'), false);
  for (const mode of ['performance_matrix', 'packed_query_evidence_probe'])
    assert.equal(runs('schedule', 'refs/heads/main', {[mode]: true}), false);
  for (const producer of ['success', 'failure', 'cancelled', 'skipped', undefined]) {
    assert.equal(runs('schedule', 'refs/heads/main', {}, {admission: 'success', producer}), true,
      'Valid admission must preserve the real producer outcome in the monitor');
    for (const admission of ['failure', 'cancelled', 'skipped', undefined])
      assert.equal(runs('schedule', 'refs/heads/main', {}, {admission, producer}), false,
        'Failed admission cannot reach the fresh-package monitor fallback');
  }
});

test('push applicability reads only exact authenticated endpoints and keeps deleted/renamed paths', () => {
  const before = 'c'.repeat(40), payload = {ref: 'refs/heads/main', before, after: head};
  const calls: (readonly string[])[] = [];
  const git = (args: readonly string[]) => { calls.push(args); return args[0] === 'rev-parse' ? head : 'src/deleted.mbt\0packages/sdk/renamed.mjs\0'; };
  assert.deepEqual(readPushChanges(payload, head, git).paths, ['src/deleted.mbt', 'packages/sdk/renamed.mjs']);
  assert.deepEqual(calls, [['rev-parse', 'HEAD'], ['diff', '--no-renames', '--name-only', '-z', before, head, '--']]);
  for (const patch of [{before: null}, {before: '0'.repeat(40)}, {before: 'bad'}, {after: before}, {ref: 'refs/heads/other'}])
    assert.throws(() => readPushChanges({...payload, ...patch} as Parameters<typeof readPushChanges>[0], head, git));
  assert.throws(() => readPushChanges(payload, head, args => args[0] === 'rev-parse' ? head : 'truncated'));
  assert.throws(() => readPushChanges(payload, head, () => { throw Error('missing base object'); }));
});

test('same-environment duplicate checks retain one explicit owner without weakening platform evidence', () => {
  const pkg = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {scripts: Record<string, string>};
  assert(pkg.scripts['check:retained-boundary'].includes('adapters/store-local/publication-commit-owner.test.mjs'));
  assert(!jobs.host.steps.some(step => step.run?.startsWith('node --test adapters/store-local/publication-commit-owner.test.mjs')));
  assert(pkg.scripts['check:distribution-client'].includes('scripts/owned-scratch.test.mjs'));
  const scratch = jobs.lint.steps.find(step => step.run === 'node --test scripts/owned-scratch.test.mjs');
  for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(scratch!, profile), true);
  for (const profile of ['draft', 'draft-focused', 'documentation']) assert.equal(draftStepEnabled(scratch!, profile), false);
  assert.deepEqual(Object.entries(jobs).flatMap(([name, job]) =>
    job.steps?.filter(step => step.run?.split(/\s+/u).includes('scripts/owned-scratch.test.mjs'))
      .map(() => name) ?? []), ['lint'], 'normal scratch checks have one runtime-independent owner');
  assert(jobs.lint.steps.some(step => step.run === 'node --test scripts/dependency-isolation-scratch.test.mjs'));
  // Operation inventory remains fail-fast before fan-out: deleting that safety
  // admission is not justified merely because spec also checks the inventory.
  assert(jobs.preflight.steps.some(step => step.run === 'node --test scripts/pure-operation-inventory.test.mjs' && !step.if));
});


test('mandatory packed query CI selects its finite full-corpus envelope inside the job', () => {
  const job = jobs['client-packed'];
  assert.equal(job['timeout-minutes'], 45);
  const step = job.steps.find(value => value.id === 'packed-query');
  assert.ok(step);
  assert.equal(step.env.ACTQL_TEST_QUERY_TIMEOUT_MS, '1800000');
  assert.match(step.run!, /node scripts\/test-packed-public-query\.mjs/u);
  assert.doesNotMatch(step.run!, /--[a-z-]+-only/u);
  assert.ok(job['timeout-minutes'] * 60_000 > Number(step.env.ACTQL_TEST_QUERY_TIMEOUT_MS) + 120_000,
    'the whole job retains time for installation, other selected checks and original Saved');
});

test('a Ready PR that changes no Core target input directory uses JS core and main keeps every target', () => {
  for (const paths of [['scripts/check-canonical-json.mjs'], ['scripts/ci-core-partitions.mjs', 'scripts/fixtures/read.json'],
    ['adapters/host-node/completion-custody.test.mts'],
    ['scripts/interface-owners/host-functional/interface-boundaries.json', 'adapters/host-node/session.mjs'],
    ['packages/sdk/index.mjs', 'docs/guides/sdk.md'], ['docs/spec/language.md'], ['new-tool/config.json']]) {
    const ready = validateSelection(selectTargets(paths, {draft: false}));
    assert.equal(ready.profile, 'full', paths[0]); assert.deepEqual(ready.targets, ['js'], paths[0]);
    assert.equal(ready.macos, false); assert.equal(ready.darwinWheels, false);
    assert.match(ready.reason, /No Core target input directory changed/u);
    // Only the Wasm and Native Core legs are omitted; every other family stays required.
    for (const name of ['core', 'host', 'client', 'native', 'native-cli-installed', 'python-wheels'])
      assert.equal(gateJobRequired(ready, name), true, `${paths[0]}/${name}`);
    assert.equal(gateJobRequired(ready, 'native-macos'), false);
    const main = validateSelection(selectTargets(paths, {event: 'push'}));
    assert.deepEqual(main.targets, all, paths[0]); assert.equal(main.macos, true); assert.equal(main.darwinWheels, true);
    assert.equal(validateSelection(selectTargets(paths, {draft: true})).profile, 'draft');
    for (const event of ['schedule', 'workflow_dispatch'])
      assert.deepEqual(validateSelection(selectTargets(paths, {event})).targets, all, event);
  }
});

test('Core target input directories, manifests, native sources, the selector and macOS selectors keep every target', () => {
  for (const path of ['src/scalar/value.mbt', 'vendor/runtime/code.mbt', 'spec/contracts/pin.json', 'portability/corpus/value.json',
    'proofs/relation-pipeline/run.mjs', '.github/workflows/ci.yml', '.github/actions/setup-toolchain/action.yml',
    'packages/python-sdk/tests/test_client.py', 'packages/python-local-runtime/pyproject.toml',
    'moon.mod', 'toolchain.json', 'package-lock.json', 'adapters/workers/package.json', 'src/a/moon.pkg',
    'tests/native/read.c', 'adapters/host-node/native/api.h', 'packages/local-node/core.wasm',
    'scripts/ci-targets.mjs', 'scripts/ci-targets.mts']) {
    assert.deepEqual(selectTargets([path, 'scripts/release-check.mjs'], {draft: false}).targets, all, path);
  }
  // The existing macOS workload selector still owns the Native drivers.
  for (const path of ['scripts/native-core-c-compiler.mts', 'scripts/test-native-core.mts']) {
    const workload = validateSelection(selectTargets([path], {draft: false}));
    assert.deepEqual(workload.targets, all, path); assert.equal(workload.macos, true, path);
  }
});
