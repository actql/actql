import {workflowCommands} from './fixtures/workflow-commands.fixture.mjs';
import {linkedMoonArtifact, linkedMoonJsSource} from './build-sdk-package.mjs';
import {releaseArtifactDigest} from '../benchmarks/retained-results/release-artifacts.mjs';
import {validateNativeCliArtifactInputs} from './native-cli-ci-artifact.mjs';
import {assertAllTestsPassed, nodeTestArguments, registeredNodeTestNames} from './test-execution.mjs';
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
import {pullRequestDraft, readChanges, selectTargets, validateSelection, verifyGate, maintenanceFiles, documentationFiles, gateJobs, pythonWheelAcceptanceRequired, pythonWheelMatrix, deepProofRequired, differentialInput, gateJobRequired, readPushChanges, toolingRoots} from './ci-targets.mjs';
import type {CiPlan} from './ci-targets.mjs';
import {parseCommands} from './verification-actions.mjs';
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
  strategy: {'fail-fast': boolean; matrix: {target: string; partition: string[]; scope?: string;
    exclude: {target: string; partition: string}[]}};
  'runs-on': string; 'timeout-minutes': number | string; 'continue-on-error'?: boolean;
};
type CIWorkflow = {
  permissions: Record<string, string>;
  concurrency: {group: string; 'cancel-in-progress': string; queue?: string};
  jobs: Record<string, WorkflowJob>;
  on: {pull_request: {types: string[]}; schedule: {cron: string}[];
    workflow_dispatch: {inputs: Record<string, {type: string; description: string; options?: string[]; default?: boolean | string}>};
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
const packageScripts: Record<string, string> = JSON.parse(
  readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts;
function workflowArgv(run: string | undefined, stack: readonly string[] = []): string[][] {
  return parseCommands(run).commands.flatMap(({argv}) => {
    const [command, action, script] = argv;
    if (command !== 'npm' || action !== 'run' || !packageScripts[script] || stack.includes(script)) return [argv];
    return [`pre${script}`, script, `post${script}`].flatMap(name => workflowArgv(packageScripts[name], [...stack, script]));
  });
}
const stepCalls = (step: WorkflowStep, file: string) =>
  workflowArgv(step.run).some(argv => argv.includes(file));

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

test('early Source admission runs original recipes once and refuses plan publication on failure', t => {
  const steps = jobs['select-targets'].steps, select = steps.find(step => step.id === 'select');
  const recipes = ['check:contract-versions', 'check:client-types'];
  const preparation = steps.filter(step => step.run?.trim() === 'npm ci');
  const tools = steps.filter(step => step.uses?.startsWith('actions/setup-node@'));
  const enabledInNormalRun = (condition: string | undefined, docs: boolean) =>
    !condition || runInNewContext(condition.replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`), {
      inputs: {},
      steps: {'documentation-candidate': {outputs: {required: String(docs)}}, 'moon-candidate': {outputs: {required: 'false'}}},
    });
  for (const recipe of recipes) {
    const selected = Object.entries(jobs).flatMap(([job, value]) => (value.steps ?? [])
      .filter(step => step.run?.trim().split(/\s+/u).join(' ') === `npm run ${recipe}`)
      .map(step => ({job, step})));
    for (const docs of [false, true]) {
      const step = selected[0].step;
      const enabled = enabledInNormalRun(step.if, docs);
      assert.equal(enabled, recipe !== 'check:client-types' || !docs);
    }
  }
  const graph = steps.find(step => step.id === 'moon-candidate');
  const prefix = steps.slice(0, steps.indexOf(select!) + 1).filter(step => step.run && enabledInNormalRun(step.if, false));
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
    'packages/client-wire/index.d.ts', 'scripts/fixtures/independent-rest/project.typecheck.mts']) {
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
    const step = (job === 'native' ? [...nativeCases('native'), ...jobs['native-http'].steps] : jobs[job].steps).find(row => row.name === name);
    assert.ok(step);
    assert.equal(step.if, undefined);
    assert.equal(step['continue-on-error'], undefined);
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
  const retainedChain = 'scripts/test-native-resident-site.mjs --retained-chain-only';
  const expected = [...workflowArgv(manifest.scripts['check:native-http-client'])
    .map(([, ...args]) => args.join(' ')), retainedChain];
  const enabled = (expression: string | undefined, outcome: string, cancelled: boolean) => expression === undefined ||
    runInNewContext(expression.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
      .replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`),
    {steps: {'native-preparation': {outcome}}, cancelled: () => cancelled}, {timeout: 100});
  const root = mkdtempSync(join(tmpdir(), 'actql-native-independent-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const log = join(root, 'calls');
  writeFileSync(join(root, 'node'), '#!/bin/sh\nprintf "%s|%s\\n" "$*" "$ACTQL_TEST_SCRATCH_ROOT" >> "$ACTQL_CALL_LOG"\n' +
    'exit "$ACTQL_FIXTURE_EXIT"\n');
  chmodSync(join(root, 'node'), 0o755);
  const linuxOwned = new Set([
    retainedChain,
    'scripts/test-native-salesforce-effect-preview.mjs',
    'scripts/test-native-remote-runtime.mjs',
    'scripts/test-native-resident-site.mjs --effect-computation-only',
    'scripts/test-native-resident-site.mjs --observation-replay-only',
    'scripts/test-native-resident-site.mjs --release-recovery-only',
  ]);
  let selectedCount = 0;
  for (const name of ['native', 'native-macos']) {
    const selectedCommands = name === 'native-macos'
      ? [expected[0], ...expected.filter(command => !linuxOwned.has(command))] : expected;
    selectedCount += selectedCommands.length;
    writeFileSync(log, '');
    const http = name === 'native' ? jobs['native-http'].steps.find(step => step.id === 'native-http')
      : nativeCases(name).find(step => step.id === 'native-http');
    const steps = [http,
      ...nativeCases(name).filter(step => step.id?.startsWith('native-') && step.id !== 'native-http' && step.name!.startsWith('Test '))];
    const results = steps.map((step, index) => {
      const independent = name === 'native' && step!.id === 'native-http';
      const condition = independent ? step!.if : nativeCaseCondition(name, step!);
      assert.equal(enabled(condition, 'success', false), true);
      assert.equal(enabled(condition, 'failure', false), independent);
      assert.equal(enabled(condition, 'success', true), independent);
      assert.equal(step!['continue-on-error'], undefined, 'a failed case must still fail the job');
      return spawnSync('bash', ['-eo', 'pipefail', '-c',
        (name === 'native' ? 'ulimit() { test \"$*\" = \"-S -s 65536\"; }\n' : '') + step!.run], {
        cwd: root, encoding: 'utf8', timeout: 5000,
        env: {...process.env, PATH: root + ':' + process.env.PATH,
          ACTQL_TEST_SCRATCH_ROOT: step!.env.ACTQL_TEST_SCRATCH_ROOT.replace('${{ runner.temp }}', root),
          ACTQL_CALL_LOG: log, ACTQL_FIXTURE_EXIT: index === 0 ? '7' : '0'},
      });
    });
    assert.equal(results[0].status, 7, results[0].stderr);
    assert(results.slice(1).every(result => result.status === 0));
    const observed = readFileSync(log, 'utf8').trim().split('\n').map(line => line.split('|'));
    assert.equal(observed.length, selectedCommands.length);
    assert.deepEqual(new Set(observed.map(([argv]) => argv)), new Set(selectedCommands));
    assert.equal(new Set(observed.map(([, scratch]) => scratch)).size, selectedCommands.length);
    const preparation = nativeWorkload(name).steps.find(step => step.id === 'native-preparation')!;
    const prepared = parseCommands(preparation.run!.replaceAll('${{ runner.temp }}', root)).commands;
    assert(prepared.some(({argv}) => argv.includes('scripts/prepare-native-runtime-bundle-fixture.mjs')));
  }
  assert(selectedCount > 0);
  for (const id of ['packed-materials', 'packed-redelivery', 'packed-output-report']) {
    const condition = nativeCaseCondition('native', nativeCases('native').find(step => step.id === id)!);
    assert.equal(enabled(condition, 'success', false), true);
    assert.equal(enabled(condition, 'failure', false), false);
    assert.equal(enabled(condition, 'success', true), false);
  }
});

test('SQLite physical regressions require their prepared macOS Native owner', t => {
  const fixture = workflowCommands(t, ['node', 'curl', 'wget']);
  const selection = selectTargets(['src/platform_native/sqlite/sqlite_stub.c'], {draft: false});
  assert.equal(selection.profile, 'full');
  assert.equal(gateJobRequired(selection, 'native-macos'), true);
  const matches = ['native', 'native-macos'].flatMap(family => nativeCases(family)
    .filter(row => stepCalls(row, 'scripts/test-native-sqlite-read-statement.mjs')).map(step => ({family, step})));
  assert.equal(matches.length, 1);
  const [{family, step}] = matches;
  assert.equal(family, 'native-macos');
  const actualCondition = nativeCaseCondition(family, step);
  assert(actualCondition);
  const condition = actualCondition.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`);
  for (const outcome of ['success', 'failure', 'skipped']) for (const cancelled of [false, true]) {
    assert.equal(runInNewContext(condition, {cancelled: () => cancelled,
      steps: {'native-preparation': {outcome}}}, {timeout: 100}), outcome === 'success' && !cancelled);
  }
  assert.equal(step['continue-on-error'], undefined);
  assert.equal(step['timeout-minutes'], 5);
  const prepared = join(fixture.root, 'native-preparation.json');
  const recorded = fixture.run(step.run!, {env: {ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION: prepared},
    keys: ['ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION']});
  assert.equal(recorded.calls.length, 1);
  assert.equal(recorded.calls[0].command, 'node');
  assert.equal(recorded.calls[0].env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION, prepared);
  const env = {...process.env};
  delete env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION;
  const original = new URL('./test-native-sqlite-read-statement.mjs', import.meta.url);
  const missing = spawnSync(process.execPath, [fileURLToPath(original)],
    {encoding: 'utf8', timeout: 5000, maxBuffer: 65536, env});
  assert.equal(missing.status, 1);
  assert.ifError(missing.error);
  assert.match(missing.stderr, /same job exact-source Native component preparation is required/u);
  const probe = `import {registerHooks} from 'node:module';
    const module = 'data:text/javascript,' + encodeURIComponent("export function runFocusedTests(kind, argv, options) {" +
      "console.log(JSON.stringify({kind, argv, all: options.requireAllPassed, prepared: process.env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION})); return 7;}");
    registerHooks({resolve(specifier, context, next) {
      return specifier === './test-execution.mjs' ? {url: module, shortCircuit: true} : next(specifier, context);
    }});
    await import(process.argv[1]);
  `;
  const selected = spawnSync(process.execPath, ['--input-type=module', '-e', probe, original.href],
    {encoding: 'utf8', timeout: 5000, env: {...env, ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION: prepared}});
  assert.ifError(selected.error);
  assert.equal(selected.status, 7, selected.stderr);
  assert.deepEqual(JSON.parse(selected.stdout), {kind: 'node', argv: ['scripts/native-sqlite-read-statement.test.mjs'],
    all: true, prepared});
});

test('macOS HTTP retains its original command under shared preparation and a mandatory joined outcome', t => {
  const workload = nativeWorkload('native-macos');
  assert.equal(workload['runs-on'], 'macos-15');
  const runtime = nativeGroups['native-macos'].find(group => group.name === 'runtime');
  const http = runtime!.steps.find(step => step.id === 'native-http');
  assert(http);
  assert.equal(http.timeoutMinutes, 115);
  const controls = nativeGroups['native-macos'].flatMap(group => group.steps)
    .filter(step => step.id === 'native-http-controls');
  assert.equal(controls.length, 1);
  assert.equal(controls[0].timeoutMinutes, http.timeoutMinutes);
  const fixture = workflowCommands(t, ['node']);
  const keys = ['ACTQL_TEST_SCRATCH_ROOT', 'ACTQL_TEST_NATIVE_HTTP_FOCUS',
    'ACTQL_TEST_PRESERVE_SCRATCH', 'ACTQL_TEST_NATIVE_HTTP_SOURCE_OWNER'];
  const paths = new Set();
  for (const [step, focus] of [[http, 'http-packages'], [controls[0], 'http-controls']] as const) {
    const env = Object.fromEntries(Object.entries(step.env).map(([key, value]) =>
      [key, value.replace('${{ runner.temp }}', fixture.root)]));
    const actual = fixture.run(step.run!, {env, keys});
    assert.equal(actual.status, 0, actual.stderr);
    assert.equal(actual.calls.length, 1);
    const [child] = actual.calls;
    assert(child.argv.includes('scripts/test-native-http-client.mjs'));
    assert.equal(child.env.ACTQL_TEST_NATIVE_HTTP_FOCUS, focus);
    assert.equal(child.env.ACTQL_TEST_PRESERVE_SCRATCH, '1');
    assert.equal(child.env.ACTQL_TEST_NATIVE_HTTP_SOURCE_OWNER,
      focus === 'http-packages' ? 'linux-http+darwin-core-source' : undefined);
    assert(child.env.ACTQL_TEST_SCRATCH_ROOT.startsWith(fixture.root + '/'));
    paths.add(child.env.ACTQL_TEST_SCRATCH_ROOT);
  }
  assert.equal(paths.size, 2);
  assert.equal(nativeCases('native-macos').filter(step => step.id === 'native-http').length, 1);
  assert.equal(workload.outputs['native-http-result'], '${{ steps.native-background.outputs.native-http-result }}');
  const gate = jobs['native-http-macos'];
  const selected = gate.steps[0];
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

test('Native retained verification builds exactly its checked release module inventory', async t => {
  const step = nativeCases('native').find(step => step.name === 'Verify registered Native retained product path');
  assert(step?.run);
  const fixture = workflowCommands(t, ['node', 'moon']);
  const owner = 'cmd/native_retained_case_probe';
  const binary = join(fixture.root, 'compiler-output', 'native_retained_case_probe.exe');
  const artifact = (name: string, backend: string, path: string) => JSON.stringify({
    $message_type: 'artifact', package: `actql/actql/${name}`, target_backend: backend, path,
  });
  const js = artifact(owner, 'js', 'wrong-backend.js');
  const otherNative = artifact('cmd/native_client', 'native', 'wrong-package.exe');
  const output = [js, otherNative, artifact(owner, 'native', binary)].join('\n');
  assert.equal(linkedMoonArtifact(output, owner, 'native'), binary);
  assert.equal(linkedMoonJsSource(output, owner), 'wrong-backend.js');
  assert.throws(() => linkedMoonArtifact([js, otherNative].join('\n'), owner, 'native'),
    /Missing MoonBit Native artifact/u);
  const run = fixture.run(step.run, {
    keys: ['ACTQL_NATIVE_CALIBRATION_PROFILE', 'ACTQL_NATIVE_RETAINED_PROBE'],
    stdout: {moon: output + '\n', node: binary + '\n'},
  });
  assert.equal(run.status, 0, run.stderr);
  const [build, native, ...checks] = run.calls;
  assert.equal(build.command, 'node');
  assert.equal(build.argv[0], 'scripts/stage-node-runtime.mjs');
  const targets = build.argv.slice(1);
  assert.equal(new Set(targets).size, targets.length);
  const files = targets.map(target => join(fixture.root, '_build/js/release/build',
    target, target.split('/').at(-1)! + '.js'));
  for (const path of files) {
    mkdirSync(dirname(path), {recursive: true});
    writeFileSync(path, path);
  }
  const all = await releaseArtifactDigest(fixture.root);
  for (const path of files) {
    writeFileSync(path, path + ': changed');
    assert.notEqual(await releaseArtifactDigest(fixture.root), all, path);
    writeFileSync(path, path);
  }
  assert.equal(native.command, 'moon');
  assert(native.argv.includes('src/cmd/native_retained_case_probe'));
  assert.equal(native.argv[native.argv.indexOf('--target') + 1], 'native');
  assert(native.argv.includes('--release') && native.argv.includes('--output-json'));
  assert.equal(run.calls.filter(call => call.command === 'moon').length, 1);
  assert.equal(step.shell, 'bash');
  const failed = fixture.run(step.run, {refuse: ['moon', ...native.argv].join(' ')});
  assert.equal(failed.status, 7, failed.stderr);
  assert.deepEqual(failed.calls.map(call => call.argv), [build.argv, native.argv]);
  assert.equal(checks.filter(call => call.argv[0] === '--input-type=module').length, 1);
  const cases = checks.filter(call => call.argv.includes('benchmarks/retained-results/native-case-probe.mjs'));
  assert.equal(cases.length, 2);
  assert.deepEqual(new Set(cases.flatMap(call => call.argv.slice(1))), new Set([
    'native-acquisition-full-validation-low-selectivity/narrow/100', 'fixed-join-count-shrinking-intermediate/narrow/1000',
  ]));
  const calibration = checks.findIndex(call => call.argv.includes('benchmarks/retained-results/native-estimate-calibration.mjs'));
  const consumer = checks.findIndex(call => call.argv.includes('scripts/test-native-direct-pair.mjs'));
  assert(calibration >= 0 && consumer > calibration);
  assert.deepEqual(new Set(checks[calibration].argv.slice(1, -1)), new Set([
    'native-acquisition-full-validation-low-selectivity/narrow/1000',
    'native-acquisition-full-validation-low-selectivity/narrow/100',
  ]));
  assert.equal(checks[calibration].argv.at(-1), checks[consumer].env.ACTQL_NATIVE_CALIBRATION_PROFILE);
  for (const call of [...cases, checks[calibration], checks[consumer]]) {
    assert.equal(call.env.ACTQL_NATIVE_RETAINED_PROBE, binary);
  }
  assert.equal(nativeCaseCondition('native', step),
    "${{ !cancelled() && steps.native-preparation.outcome == 'success' && steps.native-background.outcome == 'success' }}");
});

test('normal lint executes installed-interface correspondence controls once', () => {
  const file = 'scripts/installed-interface-correspondence.test.mjs';
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation']) {
    const owners = Object.entries(jobs).flatMap(([job, value]) => (value.steps ?? [])
      .filter(step => stepCalls(step, file) && (job !== 'lint' || draftStepEnabled(step, profile)))
      .flatMap(step => workflowArgv(step.run).filter(argv => argv.includes(file)).map(() => job)));
    assert.deepEqual(owners, ['full', 'maintenance', 'focused-tests'].includes(profile) ? ['lint'] : [], profile);
  }
});

test('normal lint executes behavioral operation performance assessment tests', () => {
  for (const [file, draft] of [
    ['scripts/benchmark-node-operations.test.mjs', false],
    ['scripts/operation-performance-policy.test.mjs', true],
  ] as const) {
    const match = jobs.lint.steps.filter(step => stepCalls(step, file));
    assert.equal(match.length, 1, file);
    for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
      assert.equal(draftStepEnabled(match[0], profile),
        profile !== 'documentation' && (draft || !profile.startsWith('draft')), `${file}/${profile}`);
  }
});

test('normal lint executes ordinary process collector protocol tests', () => {
  const file = 'scripts/benchmark-ordinary-processes.test.py';
  const selected = jobs.lint.steps.filter(step => stepCalls(step, file));
  assert.equal(selected.length, 1);
  const argv = workflowArgv(selected[0].run).find(args => args.includes(file))!;
  assert.match(argv[0], /^python(?:3(?:\.\d+)?)?$/u);
  for (const flag of ['-I', '-B']) assert(argv.slice(1, argv.indexOf(file)).includes(flag));
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
    assert.equal(draftStepEnabled(selected[0], profile), ['full', 'maintenance', 'focused-tests'].includes(profile));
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
test('manual normal dispatch retains all full-family obligations, separate from probes', () => {
  const inputs = workflow.on.workflow_dispatch.inputs;
  const selection = validateSelection(selectTargets([], {event: 'workflow_dispatch'}));
  assert.equal(selection.profile, 'full');
  assert.deepEqual(selection.targets, all);
  assert.equal(Object.hasOwn(selection, 'mainBaseline'), false);
  const results: Record<string, NonNullable<GateNeeds[string]>> = Object.fromEntries(gateJobs.map(name => [name, {result: 'success'}]));
  results['main-performance'] = {result: 'skipped'};
  results['health-quick'] = {result: 'skipped'};
  results['focused-tests'] = {result: 'skipped'};
  results['native-macos'] = {result: 'skipped'};
  results['python-native-linux'] = {result: 'skipped'};
  results['python-wheels'].outputs = {'linux-x64': 'a'.repeat(40), 'darwin-arm64': 'a'.repeat(40)};
  verifyGate({sourceRevision: 'a'.repeat(40), selection}, results, {event: 'workflow_dispatch', sourceRevision: 'a'.repeat(40)});
  for (const status of ['failure', 'skipped', undefined]) {
    assert.throws(() => verifyGate({sourceRevision: 'a'.repeat(40), selection},
      {...results, core: {result: status}}, {event: 'workflow_dispatch', sourceRevision: 'a'.repeat(40)}));
  }
});
test('active main finishes while pending work coalesces and manual campaigns have separate groups', () => {
  const prefix = '${{ github.workflow }}-${{ github.ref }}-${{ ';
  const selectGroup = workflow.concurrency.group.slice(prefix.length, -3);
  for (const [inputs, group] of [[{}, 'normal'],
    [{native_shared_remote_linux: false}, 'normal'],
    [{native_shared_remote_linux: true}, 'linux-shared-remote'],
    [{diagnostic_job: 'client-distribution'}, 'diagnostic'],
    [{performance_matrix: true, native_shared_remote_linux: true}, 'performance'],
    [{packed_query_evidence_probe: true, native_shared_remote_linux: true}, 'evidence-probe']]) {
    assert.equal(runInNewContext(selectGroup, {inputs, github: {event_name: 'workflow_dispatch'}}, {timeout: 100}), group);
  }
  assert.equal(runInNewContext(selectGroup, {inputs: {}, github: {event_name: 'schedule'}}, {timeout: 100}), 'schedule');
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
}

for (const [name, driver, output] of [
  ['prepared constructor cohorts', 'test_native_prepared_controls.py', '_build/native-prepared-controls/'],
  ['working carrier custody', 'test_native_working_origin.py', '_build/native-working-origin/'],
]) {
}

test('whole-family scheduling retains the core matrix and complete selected proof campaigns', () => {
  const timeout = jobs['core-common']['timeout-minutes'];
  for (const target of ['js', 'wasm', 'native']) {
    assert.equal(runInNewContext(String(timeout).slice(3, -2),
      {matrix: {target}}, {timeout: 100}), target === 'native' ? 90 : 30);
  }
  const check = jobs.check;
  for (const name of ['proof-checks', 'pipeline-differential', 'proof-mutations']) {
  }
  const differential = jobs['pipeline-differential'].steps.map(step => step.run ?? '').join('\n');
  // The proof mutation campaign does not gate a pull request or the aggregate check.
  const mutation = 'proof-mutations';
  assert(!gateJobs.includes(mutation) && !check.needs.includes(mutation) && !jobs.client.needs.includes(mutation), mutation);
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
  const ordinary = validateSelection(selectTargets(['src/unregistered/engine.mbt'], {event: 'push'}));
  assert.equal(validateSelection(selectTargets(['README.md'])).schema, 'actql-ci-targets/0.1');
  for (const file of ['ci-targets.mts', 'ci-targets.test.mts']) {
    const selected = validateSelection(selectTargets([['scripts', file].join('/')], {event: 'push'}));
    assert.equal(selected.schema, ordinary.schema);
    assert.equal(selected.profile, ordinary.profile);
    assert.deepEqual(selected.targets, ordinary.targets);
    assert.deepEqual(gateJobs.filter(name => gateJobRequired(selected, name)),
      gateJobs.filter(name => gateJobRequired(ordinary, name)));
  }
  const previous = ['actql-ci-targets', '1'].join('/');
  assert.throws(() => validateSelection({...selectTargets(['README.md']), schema: previous}));
});

test('reviewed evaluation test modifications retain the existing light gate', () => {
  const paths = ['examples/infer-evaluation/evaluate.test.mjs',
    'examples/infer-evaluation/compare-source-instructions.test.mjs'];
  for (const path of paths) {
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
  for (const [name, requirements] of Object.entries({
    preflight: ['scripts/spec-family-imports.test.mjs', 'scripts/update-document-metadata.mjs', 'scripts/ci-preflight.mjs'],
    lint: ['scripts/document-validation.test.mjs'],
    spec: ['scripts/check-document-links.mjs', 'scripts/check-document-examples.mjs'],
  })) {
    const steps = enabled(name);
    assert(steps.some(step => step.uses?.startsWith('actions/setup-node@')));
    assert(!steps.some(step => step.uses?.startsWith('./.github/actions/setup-toolchain') || step['continue-on-error']));
    const commands = steps.flatMap(step => workflowArgv(step.run));
    assert(commands.some(argv => argv[0] === 'npm' && argv[1] === 'ci'));
    assert(!commands.some(argv => argv[0] === 'moon' || argv.includes('scripts/check-moonbit-api.mjs')));
    for (const file of requirements) assert.equal(commands.filter(argv => argv.includes(file)).length, 1, file);
    if (name === 'lint') {
      const argv = commands.find(args => args.includes(requirements[0]))!;
      for (const flag of ['--timeout-seconds', '--kill-grace-seconds'])
        assert(argv.includes(flag) && Number(argv[argv.indexOf(flag) + 1]) > 0, flag);
    }
  }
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
const pythonWheelWorkflowNeeds = (selection: Selection) => {
  const matrix = pythonWheelMatrix(selection);
  return {
    'select-targets': {result: 'success', outputs: {
      profile: selection.profile, targets: JSON.stringify(selection.targets), macos: String(selection.macos),
      python_wheels: String(matrix.include.length > 0), python_wheel_matrix: JSON.stringify(matrix),
      python_native_acceptance: String(gateJobRequired(selection, 'python-native-linux')),
    }},
  };
};

test('the gate requires the selected differential pipeline run', () => {
  const selection = selectTargets(['src/unregistered/engine.mbt']);
  for (const result of ['failure', 'cancelled', 'skipped']) {
    const candidate = results(selection);
    candidate['pipeline-differential'] = {result};
    assert.throws(() => verifyGate(plan(selection), candidate, context), /pipeline-differential/u);
  }
});
test('aggregate workflow expressions run on mixed failures and skip only wholly unselected families', () => {
  for (const [name, groups] of [['client', ['client-packages', 'client-supported-versions', 'client-supported-sdk-versions', 'client-distribution', 'client-distribution-native', 'client-distribution-callers', 'client-distribution-packed', 'native-cli-installed', 'client-packed', 'client-packed-connectors', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce', 'client-model-packed', 'phase2-source-run']]] as const) {
    const select = (profile: string) => ({'select-targets': {result: 'success', outputs: {profile}}});
    const skipped = {...select('tooling'), ...Object.fromEntries(groups.map(group => [group, {result: 'skipped'}]))};
    assert.equal(scheduled(name, skipped), false);
    assert.equal(scheduled(name, {...skipped, ...select('full')}), true);
    for (const group of groups) for (const result of ['success', 'failure', 'cancelled', undefined]) {
      assert.equal(scheduled(name, {...skipped, [group]: {result}}), true, `${name}/${group}/${result}`);
    }
    assert.equal(scheduled(name, {...select('full'), ...Object.fromEntries(groups.map(group => [group, {result: 'success'}]))}), true);
    assert.equal(scheduled(name, skipped, {performance_matrix: true}), false);
  }
});

test('every heavy primitive is selected as one complete job and lint/spec always retain their tests', () => {
  const heavy = ['core', 'host', 'client-packages', 'client-readme-packed', 'client-direct-model', 'client-supported-versions', 'client-supported-sdk-versions', 'client-distribution', 'client-distribution-native', 'client-distribution-callers',
    'client-distribution-packed', 'client-packed', 'client-packed-connectors', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce',
    'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native', 'proof-checks', 'pipeline-differential', 'native-macos', 'python-wheels',
    'native-separated-network', 'workers', 'connector-addition', 'duckdb-node'];
  const full = pythonWheelWorkflowNeeds(selectTargets([], {event: 'push'}));
  Object.assign(full['select-targets'].outputs, {deep_proofs: 'true', macos: 'true'});
  for (const name of heavy) {
    assert.equal(scheduled(name, {'select-targets': {outputs: {profile: 'maintenance', targets: '["js"]', macos: 'false'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}}), false);
    assert.equal(scheduled(name, {...full, lint: {result: 'success'}, 'core-js': {result: 'success'},
      'native-cli-linux-local': {result: 'success', outputs: {'local-release-ready': 'true'}},
      'native-cli-installed': {result: 'success'}, 'client-distribution-runtime': {result: 'success'}}), true, name);
    assert.equal(scheduled(name, {'select-targets': {outputs: {profile: '', targets: '[]', macos: 'true'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}}), false);
  }
  for (const result of ['failure', 'cancelled', 'skipped']) {
    assert.equal(scheduled('client-packed-query-native', {
      'select-targets': {outputs: {profile: 'full'}}, 'native-cli-installed': {result},
    }), false);
  }
  for (const name of ['lint', 'spec']) {}
  const aggregate = 'scripts/ci-evidence.test.mjs';
  const owners = jobs.lint.steps.filter(step => stepCalls(step, aggregate));
  assert.equal(owners.length, 1);
  const root = fileURLToPath(new URL('../', import.meta.url));
  const env = {...process.env};
  delete env.NODE_TEST_CONTEXT;
  const suites = ['scripts/ci-artifacts.test.mjs', 'scripts/ci-artifact-reader.test.mjs',
    'scripts/verification-actions.test.mjs'];
  const originals = suites.map(file => {
    const names = registeredNodeTestNames([file], {cwd: root, env});
    assert(names.length > 0, file);
    return {file: join(root, file), name: names[0], names};
  });
  const aggregateNames = registeredNodeTestNames([aggregate], {cwd: root, env});
  for (const {names} of originals) for (const name of names) assert(aggregateNames.includes(name), name);
  const quote = (name: string) => name.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
  const pattern = `^(?:${originals.map(({name}) => quote(name)).join('|')})$`;
  const argv = nodeTestArguments(['--test-name-pattern', pattern, aggregate]);
  const result = spawnSync(process.execPath, argv, {cwd: root, env, timeout: 10000, encoding: 'utf8'});
  const actual = assertAllTestsPassed('node', process.execPath, argv, result);
  assert.equal(actual.counts!.tests, originals.length);
  const entries = result.stdout.split('\n').filter(line => line.startsWith('ACTQL_TEST_CASE '))
    .map(line => JSON.parse(line.slice('ACTQL_TEST_CASE '.length)));
  for (const {file, name} of originals)
    assert.equal(entries.filter(entry => entry.file === file && entry.name === name && entry.passed).length, 1);
  const forced = 'data:text/javascript,' + encodeURIComponent(
    "import test from 'node:test'; test('evidence child rejection', () => {throw new Error('Unavailable evidence');});");
  const rejected = spawnSync(process.execPath,
    ['--import', forced, ...nodeTestArguments(['--test-name-pattern', '^evidence child rejection$', aggregate])],
    {cwd: root, env, timeout: 10000, encoding: 'utf8'});
  assert.ifError(rejected.error);
  assert.equal(rejected.status, 1);
  assert.match(rejected.stdout, /Unavailable evidence/u);
});

test('full integration cannot skip, omit or fail any actual CLI acceptance job', () => {
  for (const [name, script] of [['native-cli-linux-local-installed', 'test-native-cli-source-free-install.mjs'],
    ['native-cli-linux-local-mock', 'test-native-cli-mock-install.mjs']]) {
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
    assert.equal(runInNewContext(expression, {inputs: {}, github: {event_name, event: {pull_request}}}, {timeout: 100}), expected);
  }
});

test('targeted diagnostic dispatch schedules only the selected job and its producers', () => {
  const input = workflow.on.workflow_dispatch.inputs.diagnostic_job;
  assert.equal(input.type, 'string');
  assert.equal(input.default, '');
  const admit = jobs['select-targets'].steps.find(step => step.name === 'Admit a targeted diagnostic dispatch')!;
  const runAdmission = (job: string, ref = 'refs/heads/diagnostics/candidate', conflicting = 'false', pattern = '') =>
    spawnSync('bash', ['-ec', admit.run!], {env: {...process.env,
      GITHUB_EVENT_NAME: 'workflow_dispatch', GITHUB_REF: ref, DIAGNOSTIC_JOB: job,
      DIAGNOSTIC_TEST_PATTERN: pattern, CONFLICTING_INPUT: conflicting}});
  const producers = ['select-targets', 'native-cli-linux-local', 'client-distribution-runtime'];
  const needs: GateNeeds = {
    ...Object.fromEntries(Object.keys(jobs).map(name => [name, {result: 'success', outputs: {}}])),
    'select-targets': {result: 'success', outputs: {profile: 'diagnostic', targets: '["js","wasm","native"]',
      macos: 'false', python_wheels: 'false', python_native_acceptance: 'false'}},
    'native-cli-linux-local': {result: 'success', outputs: {'local-release-ready': 'true'}},
    'python-wheels': {result: 'skipped', outputs: {}},
  };
  const diagnosticJobs = [
    'client-distribution', 'client-model-packed-22', 'client-model-packed-24',
    'client-readme-packed-22', 'client-readme-packed-24', 'client-packed-infer',
    'client-packed-composition', 'phase2-source-run',
  ];
  for (const diagnostic_job of diagnosticJobs) {
    const target = diagnostic_job.replace(/^(client-(model|readme)-packed)-(22|24)$/u, '$1')
      .replace(/^client-packed-infer$/u, 'client-packed');
    const expected = [...producers, target];
    if (target !== 'client-distribution') expected.push('client-packages');
    const enabled = Object.keys(jobs).filter(name => Boolean(scheduled(name, needs, {diagnostic_job})));
    assert.deepEqual(enabled.sort(), expected.sort(), diagnostic_job);
    assert.equal(runAdmission(diagnostic_job).status, 0, diagnostic_job);
    assert.notEqual(runAdmission(diagnostic_job, 'refs/heads/main').status, 0, diagnostic_job);
    const gateName = jobs.check.name!.slice(3, -2).trim();
    assert.equal(runInNewContext(gateName, {inputs: {diagnostic_job}}, {timeout: 100}), 'diagnostic-only');
  }
  const matrix = (expression: unknown, diagnostic_job = '') => {
    assert.equal(typeof expression, 'string');
    return runInNewContext(String(expression).slice(3, -2), {inputs: {diagnostic_job}, fromJSON: JSON.parse}, {timeout: 100});
  };
  for (const target of ['client-model-packed', 'client-readme-packed']) {
    const node = Reflect.get(jobs[target].strategy.matrix, 'node');
    assert.deepEqual(matrix(node), ['22.22.0', '24']);
    assert.deepEqual(matrix(node, target + '-22'), ['22.22.0']);
    assert.deepEqual(matrix(node, target + '-24'), ['24']);
  }
  const packed = jobs['client-packed'].strategy.matrix;
  assert.deepEqual(matrix(packed, 'client-packed-infer'), {group: ['infer']});
  const normalPacked = matrix(packed);
  const queries = Array.from({length: 6}, (_, index) => 'query-portable-' + (index + 1));
  assert.deepEqual(normalPacked.group, ['infer-single', 'infer', ...queries]);
  assert.deepEqual(normalPacked.include.map((entry: {group: string}) => entry.group), queries);
  assert.notEqual(runAdmission('unknown').status, 0);
  assert.notEqual(runAdmission('client-distribution', undefined, 'true').status, 0);
  assert.equal(runAdmission('client-distribution', undefined, undefined, '^public Model local:').status, 0);
  assert.notEqual(runAdmission('client-model-packed-22', undefined, undefined, '^public Model local:').status, 0);
  const distributionSteps = jobs['client-distribution'].steps;
  const full = distributionSteps.find(step => step.name === 'Test source-backed distribution contracts')!;
  const focused = distributionSteps.find(step => step.name === 'Test selected source-backed Model recovery')!;
  const runStep = (step: WorkflowStep, inputs: Record<string, string>) =>
    Boolean(runInNewContext(step.if!.slice(3, -2)
      .replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, key) => `steps[${JSON.stringify(key)}]`),
    {inputs, cancelled: () => false, steps: {
      'distribution-preparation': {outcome: 'success'},
      'distribution-local-runtime': {outcome: 'success'},
    }}, {timeout: 100}));
  assert.deepEqual([runStep(full, {}), runStep(focused, {})], [true, false]);
  assert.deepEqual([runStep(full, {diagnostic_job: 'client-distribution'}),
    runStep(focused, {diagnostic_job: 'client-distribution'})], [true, false]);
  const filtered = {diagnostic_job: 'client-distribution', diagnostic_test_pattern: '^public Model local:'};
  assert.deepEqual([runStep(full, filtered), runStep(focused, filtered)], [false, true]);
  assert.match(focused.run!, /--test-name-pattern/u);
  const nativeBackend = jobs['native-cli-linux-local'].steps.find(step => step.id === 'native-cli-production')!
    .env.NATIVE_CLI_COMPILER_BACKEND.slice(3, -2);
  for (const [event_name, diagnostic_job, expected] of [
    ['push', '', 'moonc-object'],
    ['pull_request', '', 'moonc-object'],
    ['schedule', '', 'c'],
    ['workflow_dispatch', '', 'moonc-object'],
    ['workflow_dispatch', 'client-distribution', 'moonc-object'],
  ]) {
    assert.equal(runInNewContext(nativeBackend, {github: {event_name}, inputs: {diagnostic_job}}), expected);
  }
});

test('ordinary external REST acceptance installs the accepted same-run Python wheel', () => {
  const job = jobs['phase2-source-run'];
  assert(job.needs?.includes('python-wheels'));
  const steps = job.steps;
  const download = steps.find(step => step.name === 'Download the accepted Linux SDK wheel for the REST read')!;
  const install = steps.find(step => step.name === 'Install the matching Python SDK for the REST read')!;
  const rest = steps.find(step => step.run === 'node scripts/check-connector-addition.mjs --public-rest')!;
  assert(steps.indexOf(download) < steps.indexOf(install) && steps.indexOf(install) < steps.indexOf(rest));
  assert.equal(download.with?.name, 'python-sdk-wheel-linux-x64-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}');
  for (const step of [download, install]) {
    const condition = step.if!.slice(3, -2).trim();
    assert.equal(runInNewContext(condition, {inputs: {}, matrix: {scope: 'interop'}}, {timeout: 100}), true);
    assert.equal(runInNewContext(condition, {inputs: {}, matrix: {scope: 'connectors'}}, {timeout: 100}), false);
    assert.equal(runInNewContext(condition, {inputs: {diagnostic_job: 'phase2-source-run'}, matrix: {scope: 'all'}}, {timeout: 100}), false);
  }
  assert.match(install.run!, /sha256sum/u);
  assert.match(install.run!, /ACTQL_CONNECTOR_ADDITION_PYTHON/u);
});

test('Packed composition isolates Source recovery and runs each command once', () => {
  const job = jobs['client-packed-composition'];
  const script = 'node scripts/test-packed-salesforce-source.mjs';
  const checks = job.steps.filter(step => step.run?.includes(script));
  const evaluate = (expression: string, context: Record<string, unknown>) =>
    runInNewContext(expression.slice(3, -2).trim(), context, {timeout: 100});
  const scopes = (diagnostic_job = '') => Array.from(evaluate(job.strategy.matrix.scope!, {
    inputs: {diagnostic_job}, fromJSON: JSON.parse,
  }) as string[]);
  const selected = (scope: string, diagnostic_job = '') => checks.filter(step =>
    evaluate(step.if!.replace(/steps\.([a-z-]+)/gu, "steps['$1']"), {
      matrix: {scope}, inputs: {diagnostic_job}, cancelled: () => false,
      steps: {'client-inputs': {outcome: 'success'}, 'composition-native': {outcome: 'success'}},
    }));
  assert.equal(job.strategy['fail-fast'], false);
  assert.equal(job['timeout-minutes'], 30);
  assert.equal(checks.length, 12);
  assert.deepEqual(scopes(), ['approvals', 'source']);
  assert.deepEqual(selected('source').map(step => step.run), [script]);
  assert.deepEqual(selected('approvals'), checks.filter(step => step.run !== script));
  const diagnostic = 'client-packed-composition';
  assert.deepEqual(scopes(diagnostic), ['all']);
  assert.deepEqual(selected('all', diagnostic).map(step => step.run), [
    script + ' --graph-raw-capacity-only', script + ' --effect-application-capacity-only', script,
  ]);
});

test('Source acceptance shards partition all ordinary cases and preserve one diagnostic job', t => {
  const job = jobs['phase2-source-run'];
  const evaluate = (expression: string, context: Record<string, unknown>) =>
    runInNewContext(expression.slice(3, -2).trim(), context, {timeout: 100});
  const select = (diagnostic_job = '') => Array.from(evaluate(job.strategy.matrix.scope!, {
    inputs: {diagnostic_job}, fromJSON: JSON.parse,
  }) as string[]);
  const artifact = job.steps.find(step => step.name === 'Preserve the ordered warehouse contrasts')!;
  const firstAcceptance = job.steps.findIndex(step => step.run === 'node scripts/check-connector-addition.mjs --public-rest');
  const install = job.steps.findIndex(step => step.id === 'install');
  assert(firstAcceptance > install && install >= 0);
  const largeModel = job.steps.filter(step => / --project-model-approval-large-file (cli|sdk)$/u.test(step.run?.trimEnd() ?? ''));
  const largeModelReports = job.steps.filter(step => step.with?.name?.startsWith('phase2-source-large-model-approval-'));
  assert.deepEqual([largeModel.length, largeModelReports.length], [2, 1]);
  const largeApproval = [...largeModel, ...largeModelReports];
  assert.deepEqual(job.steps.filter(step => largeApproval.includes(step)), largeApproval);
  assert(largeApproval.every(step => job.steps.indexOf(step) > install && job.steps.indexOf(step) < firstAcceptance));
  const cases = [...largeApproval, ...job.steps.slice(firstAcceptance)];
  const boundary = cases.findIndex(step => step.name?.startsWith('Exercise installed BigQuery Job custody'));
  const additionalBoundary = cases.findIndex(step => step.run?.includes('scripts/test-installed-static-plan-explanation.mjs'));
  assert(additionalBoundary > boundary && boundary > 0);
  const selected = (steps: WorkflowStep[], scope: string, diagnostic_job = '',
    outcome = 'success', isCancelled = false) => steps.filter(step => evaluate(step.if!, {
      matrix: {scope}, inputs: {diagnostic_job}, cancelled: () => isCancelled, steps: {install: {outcome}},
    }));
  assert.equal(job.strategy['fail-fast'], false);
  assert.equal(job['timeout-minutes'], 30);
  const ordinaryScopes = select();
  assert.equal(new Set(ordinaryScopes).size, ordinaryScopes.length);
  const interop = 'interop', runScope = 'source-runs', connectors = 'connectors', acceptance = 'acceptance';
  const modelImports = 'acceptance-model-imports';
  const engineResults = 'acceptance-engine-results', engineRecovery = 'acceptance-engine-recovery';
  const diagnostic = 'phase2-source-run';
  assert.deepEqual(select(diagnostic), ['all']);
  const engineSteps = cases.filter(step => step.name ===
    'Exercise retained Results, shared Lookup and CSV operators from the installed CLI and SDK' ||
    step.name === 'Retain installed Results and CSV operator receipts');
  const [engineCases, engineReceipts] = engineSteps;
  assert(engineCases && engineReceipts);
  const interopCases = cases.slice(0, boundary);
  const projectFileStore = cases.filter(step => step.run?.trimEnd().endsWith(' --project-file-store'));
  const listing = cases.filter(step => step.run?.trimEnd().endsWith(' listing-publication-capacity'));
  const terminalSerialization = cases.filter(step => step.run?.trimEnd().endsWith(' --terminal-serialization-capacity'));
  const lease = cases.filter(step => step.run?.trimEnd().endsWith(' --joined-https-model-lease'));
  const reports = cases.filter(step => step.with?.name === 'phase2-source-listing-and-lease-${{ github.sha }}');
  assert.deepEqual([projectFileStore, listing, terminalSerialization, lease, reports].every(group => group.length === 1), true);
  const int64Approval = cases.filter(step => step.run?.trimEnd().endsWith(' --project-model-approval-csv-int64'));
  const readOnlyEffect = cases.filter(step => step.run?.trimEnd().endsWith(' --read-only-effect'));
  const geometry = cases.filter(step => step.run?.trimEnd().endsWith(' --saved-result-read-geometry'));
  const unusedModel = cases.filter(step => step.run?.trimEnd().endsWith(' --file-effect-with-unused-model'));
  const pureMock = interopCases.filter(step => step.run?.trimEnd().endsWith(' --pure-project-mock-infer'));
  assert.deepEqual([int64Approval.length, readOnlyEffect.length, geometry.length, unusedModel.length, pureMock.length],
    [1, 1, 1, 1, 1]);
  const previousFailure = {
    matrix: {scope: interop}, inputs: {diagnostic_job: ''}, cancelled: () => false, success: () => false,
    steps: {install: {outcome: 'success'}, earlierCase: {outcome: 'failure'}},
  };
  for (const step of [...largeApproval, ...int64Approval, ...readOnlyEffect]) assert(evaluate(step.if!, previousFailure));
  for (const step of [...int64Approval, ...readOnlyEffect]) assert(!step['continue-on-error']);
  assert.deepEqual(largeModel.map(step => step.env.TMPDIR), ['cli', 'sdk'].map(entry =>
    `\${{ runner.temp }}/large-project-model-approval/${entry}`));
  assert.equal(largeModelReports[0]!.with.path,
    '${{ runner.temp }}/large-project-model-approval/*/actql-installed-source-interop-*/report.json');
  const addedInterop = [...largeApproval, ...int64Approval, ...readOnlyEffect,
    ...terminalSerialization, ...geometry, ...listing, ...lease, ...reports, ...unusedModel, ...pureMock];
  assert.deepEqual(interopCases.filter(step => addedInterop.includes(step)), addedInterop);
  assert.deepEqual(reports[0]!.with.path.trim().split('\n'), [...projectFileStore, ...listing, ...lease, ...terminalSerialization].map(step =>
    `${step.env.TMPDIR}/actql-installed-source-interop-*/report.json`));
  const originalInterop = interopCases.filter(step => !addedInterop.includes(step));
  const additional = cases.slice(additionalBoundary).filter(step => !engineSteps.includes(step));
  assert.deepEqual(selected(cases, connectors!), cases.slice(boundary, additionalBoundary));
  assert.deepEqual(selected(cases, acceptance!), additional);
  assert.deepEqual(selected(cases, acceptance!, diagnostic), []);
  const shell = workflowCommands(t, ['node', 'git']);
  const revision = 'a'.repeat(40);
  const consumer = join(shell.root, 'phase2-source-consumer');
  const platform = join(consumer, 'node_modules/@actql/cli-linux-x64-gnu');
  const duckdb = join(consumer, 'node_modules/@duckdb/node-bindings-linux-x64/libduckdb.so');
  const sourceRuns = originalInterop.find(step => step.name === 'Exercise installed Source Runs through the CLI, SDK, and HTTPS')!;
  assert.equal(sourceRuns.env.SOURCE_RUN_SCOPE, '${{ matrix.scope }}');
  assert(!sourceRuns['continue-on-error']);
  const sourceRunsReceipt = originalInterop.find(step => step.name === 'Retain installed Source Run receipts')!;
  assert(sourceRunsReceipt);
  assert.deepEqual(selected(cases, interop!), interopCases.filter(step => step !== sourceRuns && step !== sourceRunsReceipt));
  assert.deepEqual(selected(cases, runScope!), [sourceRuns, sourceRunsReceipt]);
  assert.deepEqual(selected([sourceRuns], 'all', diagnostic), [sourceRuns]);
  assert(evaluate(sourceRuns.if!, {...previousFailure, matrix: {scope: runScope}}));
  for (const [scope, options] of [[runScope!, ['--interop-with-installed-run-shapes']], ['all', []]] as const) {
    const argv = ['node', 'scripts/test-installed-local-source-interop.mjs', consumer, platform, revision, duckdb, ...options];
    const observed = shell.run(sourceRuns.run!, {env: {SOURCE_RUN_SCOPE: scope}, stdout: {git: revision},
      refuse: argv.join(' ')});
    assert.deepEqual(observed.calls.map(({command, argv: args}) => [command, ...args]),
      [['git', 'rev-parse', 'HEAD'], argv]);
    assert.equal(observed.status, 7, observed.stderr);
  }
  const lookupSelections = ['--project-listing-union-content', '--pure-lookup-consumers', '--pure-lookup-model-resume'];
  const runShapesArgv = ['scripts/test-installed-run-shapes.mjs', consumer, platform, revision];
  const acceptanceArgv = [
    ['scripts/test-installed-static-plan-explanation.mjs', consumer, platform, revision],
    ...lookupSelections.map(selection => ['scripts/test-installed-local-source-interop.mjs', consumer, platform, revision, duckdb, selection]),
    ['scripts/test-native-cli-source-free-install.mjs', '--wide-result-capacity', consumer, platform, revision,
      join(shell.root, 'phase2-source-wide-result-capacity')],
    runShapesArgv,
  ];
  const acceptanceCommands = additional.filter(step => step.run !== undefined);
  assert.equal(acceptanceCommands.length, acceptanceArgv.length);
  for (const [index, step] of acceptanceCommands.entries()) {
    assert(evaluate(step.if!, {...previousFailure, matrix: {scope: acceptance}}));
    assert(!step['continue-on-error']);
    const argv = acceptanceArgv[index]!;
    const observed = shell.run(step.run!, {env: {SOURCE_RUN_SCOPE: acceptance!}, stdout: {git: revision},
      refuse: ['node', ...argv].join(' ')});
    assert.deepEqual(observed.calls.map(({command, argv: args}) => [command, ...args]),
      [['git', 'rev-parse', 'HEAD'], ['node', ...argv]]);
    assert.equal(observed.status, 7, observed.stderr);
  }
  const shapeMatrix = acceptanceCommands.at(-1)!;
  const shapeReport = additional.at(-1)!;
  assert.equal(shapeMatrix.id, 'installed-run-shapes');
  assert.equal(shapeMatrix.env.ACTQL_TEST_PRESERVE_SCRATCH, '1');
  assert.equal(shapeMatrix.env.SOURCE_RUN_SCOPE, '${{ matrix.scope }}');
  assert.deepEqual(selected(cases, modelImports!), [shapeMatrix, shapeReport]);
  assert.deepEqual(selected(cases, modelImports!, diagnostic), []);
  const modelImportsArgv = ['node', ...runShapesArgv, '--additional-model-imports'];
  const modelImportsRun = shell.run(shapeMatrix.run!, {env: {SOURCE_RUN_SCOPE: modelImports!},
    stdout: {git: revision}, refuse: modelImportsArgv.join(' ')});
  assert.deepEqual(modelImportsRun.calls.map(({command, argv}) => [command, ...argv]),
    [['git', 'rev-parse', 'HEAD'], modelImportsArgv]);
  assert.equal(modelImportsRun.status, 7, modelImportsRun.stderr);
  for (const [scope, suffix] of [[acceptance, ''], [modelImports, '-model-imports']]) {
    const name = shapeReport.with?.name?.replace(/\$\{\{[^}]+\}\}/u, expression => evaluate(expression, {matrix: {scope}}) as string);
    assert.equal(name, 'phase2-installed-run-shapes' + suffix + '-${{ github.sha }}-${{ github.run_id }}-${{ github.run_attempt }}');
  }
  assert.equal(shapeReport.with?.path, `${shapeMatrix.env.TMPDIR}/actql-installed-run-shapes-*/report.json`);
  assert.equal(shapeReport.with?.['if-no-files-found'], 'error');
  for (const scope of [acceptance, modelImports]) {
    assert(evaluate(shapeMatrix.if!, {...previousFailure, matrix: {scope}}));
    assert(evaluate(shapeReport.if!, {...previousFailure, matrix: {scope}}));
  }
  for (const step of acceptanceCommands.slice(1, 1 + lookupSelections.length)) {
    assert.equal(step.env.ACTQL_TEST_PRESERVE_SCRATCH, '1');
  }
  for (const scope of [engineResults, engineRecovery]) {
    assert.deepEqual(selected(cases, scope), engineSteps);
  }
  for (const scope of ordinaryScopes) assert(selected(cases, scope).length > 0);
  for (const step of cases) {
    const owners = ordinaryScopes.filter(scope => selected([step], scope).length > 0).sort();
    if (shapeMatrix === step || shapeReport === step) {
      assert.deepEqual(owners, [acceptance, modelImports].sort());
    } else if (engineSteps.includes(step)) {
      assert.deepEqual(owners, [engineResults, engineRecovery].sort());
    } else {
      assert.equal(owners.length, 1, step.name);
    }
  }
  assert.equal(engineCases.env.ACTQL_TEST_PRESERVE_SCRATCH, '1');
  assert.equal(engineCases.env.ACTQL_ENGINE_RESULTS_SCOPE, '${{ matrix.scope }}');
  assert(!engineCases['continue-on-error']);
  assert.match(engineReceipts.with.path, /installed-engine-results\/store-defaults\.json/u);
  assert.match(engineReceipts.with.path, /installed-engine-results\/\*\/actql-installed-source-interop-\*\/report\.json/u);
  assert.match(engineReceipts.with.name, /acceptance-engine-recovery.*-recovery/u);
  const engineShell = workflowCommands(t, ['node', 'git', 'jq']);
  const engineConsumer = join(engineShell.root, 'phase2-source-consumer');
  const enginePlatform = join(engineConsumer, 'node_modules/@actql/cli-linux-x64-gnu');
  const engineDuckdb = join(engineConsumer, 'node_modules/@duckdb/node-bindings-linux-x64/libduckdb.so');
  const engineScratch = join(engineShell.root, 'installed-engine-results');
  const interopArgv = ['scripts/test-installed-local-source-interop.mjs', engineConsumer, enginePlatform, revision, engineDuckdb];
  const shapesArgv = ['scripts/test-installed-run-shapes.mjs', engineConsumer, enginePlatform, revision];
  const resultSelectors = [
    [...interopArgv, '--engine-internal-result', 'cli', '100', 'same-unit'],
    [...interopArgv, '--engine-internal-result', 'local', '100', 'same-unit'],
    [...interopArgv, '--engine-internal-result', 'cli', '1000', 'same-unit'],
    [...shapesArgv, '--engine-csv-providers'],
    [...interopArgv, '--project-csv-sets'],
    ...[
      '--empty-result-consumers',
      '--model-http-check-parity',
      '--serialized-csv-model-refusal',
      '--static-source-explanation',
      '--effect-mapping-refusal',
      '--project-listing-source-receipts',
      '--project-lookup-occurrence-authority',
      '--confirmed-submission-refusal-parity',
      '--engine-later-source',
      '--project-multiple-lookup-result-refusal',
    ].map(selection => [...interopArgv, selection]),
  ];
  const recoverySelectors = [
    [...interopArgv, '--engine-internal-result', 'local', '1000', 'same-unit'],
    ...['approval', 'imports', 'settlement-cuts'].map(shape => [...interopArgv, '--project-shared-lookup-model-' + shape]),
    ...['--project-shared-lookup-two-direct-inputs', '--model-send-cancellation',
      '--project-file-model-approval', '--project-model-source-retirement'].map(selection => [...interopArgv, selection]),
    [...shapesArgv, '--checkpointless-effect-recovery'],
    [...shapesArgv, '--model-settlement-recovery'],
  ];
  const allInvocations: string[] = [];
  for (const [scope, selectors] of [[engineResults, resultSelectors], [engineRecovery, recoverySelectors]] as const) {
    const engineRun = engineShell.run(engineCases.run!, {
      env: {ACTQL_ENGINE_RESULTS_SCOPE: scope},
      keys: ['ACTQL_ENGINE_PRODUCT_STORE_DEFAULTS'], stdout: {git: revision, jq: '{}'},
      refuse: ['node', ...selectors[0]!].join(' '),
    });
    assert.equal(engineRun.status, 1, engineRun.stderr);
    assert.deepEqual(engineRun.calls.slice(0, 2).map(({command, argv}) => [command, ...argv]), [
      ['git', 'rev-parse', 'HEAD'],
      ['node', join(engineConsumer, 'node_modules/actql/bin/actql.mjs'),
        'init', '--template', 'deal-review-mock', join(engineScratch, 'default-project')],
    ]);
    assert.equal(engineRun.calls[2]?.command, 'jq');
    assert.equal(engineRun.calls[2]?.argv.at(-1), join(engineScratch, 'default-project/.actql/source/run.json'));
    const calls = engineRun.calls.slice(3);
    assert.deepEqual(calls.map(({command, argv, env}) => [command, argv, env.ACTQL_ENGINE_PRODUCT_STORE_DEFAULTS])
      .sort((left, right) => JSON.stringify(left).localeCompare(JSON.stringify(right))),
    selectors.map(argv => ['node', argv, join(engineScratch, 'store-defaults.json')])
      .sort((left, right) => JSON.stringify(left).localeCompare(JSON.stringify(right))));
    allInvocations.push(...calls.map(({argv}) => JSON.stringify(argv)));
    const readback = readFileSync(join(engineScratch, 'selection-status.tsv'), 'utf8').trim().split('\n');
    assert.equal(readback.shift(), 'selector\texit\telapsed_seconds');
    assert.equal(readback.length, selectors.length);
    const statuses = readback.map(line => line.split('\t')[1]);
    assert.equal(statuses[0], '7');
    assert(statuses.slice(1).every(status => status === '0'));
  }
  assert.equal(new Set(allInvocations).size, allInvocations.length);
  assert.deepEqual(selected(addedInterop, 'all', diagnostic), [...largeApproval, ...terminalSerialization, ...listing, ...lease, ...reports]);
  assert.deepEqual(selected(addedInterop, 'all', diagnostic, 'failure'), []);
  assert.deepEqual(selected(addedInterop, 'all', diagnostic, 'success', true), []);
  const warehouse = cases.filter(step => /^Exercise (ordered|original) (BigQuery|Snowflake)/u.test(step.name!));
  assert.equal(warehouse.length, 4);
  assert.deepEqual(selected([...warehouse, artifact], connectors!), [...warehouse, artifact]);
  assert.deepEqual(selected([...warehouse, artifact], interop!), []);
  for (const scope of select()) {
    assert.deepEqual(selected(cases, scope, '', 'failure'), []);
    assert.deepEqual(selected(cases, scope, '', 'success', true), []);
  }
  assert.deepEqual(selected(cases, 'all', diagnostic), cases.filter(step => !step.if?.includes('!inputs.diagnostic_job')));
  assert.deepEqual(selected([artifact], 'all', diagnostic), []);
  assert.equal(job.name, "phase2-source-run${{ matrix.scope != 'all' && format(' ({0})', matrix.scope) || '' }}");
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
  const draftSelection = selectTargets(['scripts/ci-python-sdk-wheel.py'], {draft: true});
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
  const cross = selectTargets(['scripts/fixtures/python-sdk-native-acceptance.py'], {draft: true});
  const crossPlan = JSON.stringify(plan(cross));
  const crossRun = run(crossPlan, results(cross));
  assert.equal(crossRun.status, 0, crossRun.stderr);
  assert.match(crossRun.stdout, /PASS python-native-linux/u);
  const skippedCross = run(crossPlan, {...results(cross), 'python-native-linux': {result: 'skipped'}});
  assert.notEqual(skippedCross.status, 0);
  assert.match(skippedCross.stderr, /python-native-linux: expected success/u);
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
  }
  const step = jobs.check.steps.find(step => step.name === 'Require every selected integration obligation');
  assert.equal(step!.env.CI_PLAN, undefined);
  const planPath = step!.env.CI_PLAN_PATH.replace('${{ runner.temp }}', dir);
  const resultsPath = step!.env.RESULTS_PATH.replace('${{ runner.temp }}', dir);
  const run = (value: string, needs = outcomes, revision = head) => {
    const script = step!.run!.replaceAll('${{ needs.select-targets.outputs.plan }}', value)
      .replaceAll('${{ toJSON(needs) }}', JSON.stringify(needs));
    const scriptPath = join(dir, 'step.sh');
    writeFileSync(scriptPath, script);
    return spawnSync('bash', ['-eo', 'pipefail', scriptPath], {cwd: new URL('../', import.meta.url),
      encoding: 'utf8', env: {...process.env, CI_PLAN: '', RESULTS: '',
        CI_PLAN_PATH: planPath, RESULTS_PATH: resultsPath,
        GITHUB_SHA: revision, GITHUB_EVENT_NAME: 'push', GITHUB_STEP_SUMMARY: ''}});
  };
  const good = run(original);
  assert.equal(good.status, 0, good.stderr);
  assert.match(good.stdout, /PASS core/u);
  assert.equal(readFileSync(planPath, 'utf8'), original + '\n');
  assert.notEqual(run('{}').status, 0);
  assert.notEqual(run(original, outcomes, 'a'.repeat(40)).status, 0);
  assert.notEqual(run(original, {...outcomes, core: {result: 'failure'}}).status, 0);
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
    const journal = process.env.ACTQL_SQLITE_TEST_JOURNAL_PATH;
    fs.appendFileSync(process.env.CALLS, JSON.stringify({
      command: require('node:path').basename(process.argv[1]), args: process.argv.slice(2),
      revision: plan.sourceRevision, paths: plan.selection.paths.length,
      journal: journal ? {name: require('node:path').basename(journal),
        missing: !fs.existsSync(journal) && !fs.existsSync(journal + '.missing')} : null}) + '\\n');\n`;
  const recordingPort = recorder + `
    if (process.env.FAIL_CASE && process.argv.at(-1) === process.env.FAIL_CASE) process.exit(23);\n`;
  for (const command of ['moon', 'node']) {
    writeFileSync(join(root, 'bin', command), recordingPort, {mode: 0o755});
  }
  writeFileSync(join(root, 'bin/getconf'), '#!/bin/sh\nprintf "2\\n"\n', {mode: 0o755});
  const step = jobs['core-common'].steps.find(step => step.name === 'Test common core');
  const environment = {...process.env, CI_PLAN: '', CI_PLAN_PATH: join(root, 'plan.json'),
    ACTQL_SQLITE_TEST_JOURNAL_PATH: '', RUNNER_TEMP: root, PATH: `${join(root, 'bin')}:/usr/bin:/bin`};
  for (const target of ['js', 'wasm']) {
    const script = step!.run!.replaceAll('${{ needs.select-targets.outputs.plan }}', original)
      .replaceAll('${{ matrix.target }}', target)
      .replaceAll('${{ needs.select-targets.outputs.moon_test_selection }}', 'false');
    const scriptPath = join(root, `${target}.sh`), calls = join(root, `${target}.jsonl`);
    writeFileSync(scriptPath, script);
    const child = spawnSync('bash', ['-eo', 'pipefail', scriptPath], {encoding: 'utf8',
      env: {...environment, CALLS: calls}});
    assert.equal(child.status, 0, child.stderr);
    const observed = readFileSync(calls, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const {command, args} = observed[0];
    assert.deepEqual([command, ...args], target === 'wasm'
      ? ['node', 'scripts/ci-moon-tests.mjs', 'wasm', '--all']
      : ['moon', 'test', '--target', 'js', '--deny-warn', '-j', '2']);
    assert.deepEqual(observed[0].journal, target === 'js'
      ? {name: 'journal #?%2F café.sqlite3', missing: true} : null);
    assert.equal(observed.length, 1);
    const failedCalls = join(root, `${target}-failed.jsonl`);
    const failed = spawnSync('bash', ['-eo', 'pipefail', scriptPath], {encoding: 'utf8',
      env: {...environment, CALLS: failedCalls, FAIL_CASE: args.at(-1)}});
    assert.equal(failed.status, 23, failed.stderr);
    assert.deepEqual(readFileSync(failedCalls, 'utf8').trim().split('\n').map(line => JSON.parse(line)),
      observed);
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

test('normal workflow does not admit historical declaration evidence', () => {
  const reviewed = selectTargets(['proofs/relation-pipeline/new-record.json']);
  const historical = structuredClone(reviewed);
  assert.throws(() => validateSelection({...historical, profile: 'declaration'}));
  const needs = Object.fromEntries(Object.keys(jobs).map(name => [name, {result: 'success' as const}]));
  const outputs = {['select-targets']: {result: 'success' as const, outputs: {
    profile: reviewed.profile, targets: JSON.stringify(reviewed.targets), deep_proofs: 'true',
  }}};
  assert.equal(scheduled('proof-checks', {...needs, ...outputs}), true);
  assert.equal(scheduled('pipeline-differential', {...needs, ...outputs}), true);
  assert.throws(() => verifyGate(plan(reviewed), {...results(reviewed),
    'proof-checks': {result: 'skipped', outputs: {'historical-foundation': 'success'}}}, context));
});

test('main cumulative product changes retain all backend coverage even for portable PR paths', () => {
  for (const paths of [['proofs/relation-pipeline/new-record.json', 'src/source_span/span.mbt'], ['src/source_span/span.mbt'], ['README.md']]) {
    const selected = validateSelection(selectTargets(paths, {event: 'push', mainIntegration: false}));
    assert.equal(selected.profile, 'full'); assert.deepEqual(selected.targets, all); assert.equal(selected.macos, true);
  }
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
  const heavy = ['core', 'host', 'client-packages', 'client-readme-packed', 'client-direct-model', 'client-supported-versions', 'client-supported-sdk-versions', 'client-distribution', 'client-distribution-native', 'client-distribution-callers',
    'client-distribution-packed', 'client-packed', 'client-packed-connectors', 'client-packed-query-native', 'client-packed-composition', 'client-salesforce',
    'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native', 'proof-checks', 'pipeline-differential', 'proof-mutations',
    'native-macos', 'python-wheels', 'python-native-linux', 'native-separated-network',
    'workers', 'connector-addition', 'duckdb-node'];
  for (const profile of ['draft', 'draft-focused']) {
    const needs = {'select-targets': {outputs: {profile, targets: '["js"]', macos: 'false'}},
      lint: {result: 'success'}, 'core-js': {result: 'skipped'}};
    for (const name of heavy) assert.equal(scheduled(name, needs), false, `${profile}/${name}`);
    assert.equal(scheduled('focused-tests', needs), profile === 'draft-focused');
    for (const name of ['preflight', 'lint', 'spec', 'check']) assert.equal(scheduled(name, needs), true, name);
  }
});

function draftStepEnabled(step: WorkflowStep, profile: string, event = 'pull_request') {
  if (!step.if) return true;
  const expression = step.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  return Function('needs', 'startsWith', 'github', `return (${expression});`)(
    {'select-targets': {outputs: {profile}}}, (value: string, prefix: string) => value.startsWith(prefix),
    {event_name: event});
}
test('Explorer components require original built assets and keep Draft preparation source-only', () => {
  const steps = jobs.lint.steps;
  const types = steps.filter(step => step.name === 'Check Explorer browser and Node types');
  const prepare = steps.filter(step => step.name === 'Build Explorer component assets');
  const consume = steps.filter(step => step.name === 'Test Explorer gateway and UI components');
  const draftInstall = steps.find(step => step.run === 'npm ci');
  const readyInstall = steps.find(step => step.uses === './.github/actions/setup-toolchain');
  assert(draftInstall && readyInstall);
  for (const profile of ['draft', 'draft-focused', 'full', 'maintenance', 'focused-tests']) {
    assert.equal(draftStepEnabled(types[0], profile), true);
  }
  assert.equal(draftStepEnabled(types[0], 'documentation'), false);
  assert.equal(draftStepEnabled(draftInstall, 'draft'), true);
  assert.equal(draftStepEnabled(readyInstall, 'full'), true);
  for (const step of [prepare[0], consume[0]]) {
    assert.equal(step['continue-on-error'], undefined);
    for (const profile of ['draft', 'draft-focused']) assert.equal(draftStepEnabled(step, profile), false);
    for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(step, profile), true);
  }
});
test('fast health monitor harness runs in PR and Draft lint without enabling the main-only campaign', () => {
  const file = 'scripts/health-monitor.test.mjs';
  const selected = jobs.lint.steps.flatMap(step => workflowArgv(step.run)
    .filter(argv => argv.includes(file)).map(argv => ({step, argv})));
  assert.equal(selected.length, 1);
  const [{step, argv}] = selected;
  const deadline = Number(argv[argv.indexOf('--timeout-seconds') + 1]);
  assert(Number.isFinite(deadline) && deadline > 0 && deadline <= 120);
  for (const profile of ['draft', 'draft-focused', 'focused-tests', 'maintenance', 'full'])
    assert.equal(draftStepEnabled(step, profile), true);
  assert.equal(draftStepEnabled(step, 'documentation'), false);
  assert.equal(scheduled('health-quick', {'select-targets': {outputs: {profile: 'full'}}}), false);
});
test('Draft excludes compiler API and full specification work while Ready runs both', t => {
  // Check scheduling obligations, not a second copy of every lint command.
  // Cheap tests may be added, reordered or regrouped without changing this contract.
  for (const [name, command] of [
    ['preflight', 'scripts/check-moonbit-api.mjs'],
    ['spec', 'scripts/check-query-evidence-fixtures.mjs'],
  ]) {
    const selected = jobs[name].steps.filter(step => stepCalls(step, command));
    assert.equal(selected.length, 1, name);
    assert.equal(selected[0]['continue-on-error'], undefined);
    for (const profile of ['draft', 'draft-focused']) {
      assert.equal(draftStepEnabled(selected[0], profile), false, `${name}/${profile}`);
    }
    for (const profile of ['full', 'maintenance', 'focused-tests']) {
      assert.equal(draftStepEnabled(selected[0], profile), true, `${name}/${profile}`);
    }
    const fixture = workflowCommands(t, ['node', 'npm']);
    const ready = fixture.run(selected[0].run!);
    assert.equal(ready.status, 0, ready.stderr);
    assert.equal(ready.calls.length, 1);
    const refusal = [ready.calls[0].command, ...ready.calls[0].argv].join(' ');
    assert.equal(fixture.run(selected[0].run!, {refuse: refusal}).status, 7);
  }
  for (const name of ['lint', 'spec']) {
  }
});

test('connector dispatch checks run in every non-documentation preflight before MoonBit setup', () => {
  const file = 'scripts/connector-dispatch-boundary.test.mjs';
  const steps = jobs.preflight.steps;
  const boundary = steps.filter(step => stepCalls(step, file));
  assert.equal(boundary.length, 1);
  assert.equal(boundary[0]['continue-on-error'], undefined);
  assert(steps.indexOf(boundary[0]) < steps.findIndex(step => step.run?.includes('scripts/setup-moonbit.mts')));
  for (const profile of ['full', 'maintenance', 'focused-tests', 'tooling', 'draft', 'draft-focused', 'documentation']) {
    assert.equal(draftStepEnabled(boundary[0], profile), profile !== 'documentation', profile);
  }
  assert(!jobs.spec.steps.some(step => stepCalls(step, file)));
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
  for (const name of ['check', 'client']) {}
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

test('Source distribution and external REST acceptance use the prepared packages', t => {
  const sourceBackedCases = [
    'adapters/host-node/installed-family-content.test.mjs',
    'adapters/connectors/github/test/github-publication-cleanup.test.mjs',
  ];
  const phase2 = jobs['phase2-source-run'];
  const installed = phase2.steps.findIndex(step => step.id === 'install');
  const rest = phase2.steps.filter(step => step.run?.includes('scripts/check-connector-addition.mjs --public-rest'));
  assert.equal(rest.length, 1);
  assert(installed >= 0 && phase2.steps.indexOf(rest[0]!) > installed);
  assert.equal(rest[0]!.if, "${{ !cancelled() && steps.install.outcome == 'success' && (matrix.scope == 'all' || matrix.scope == 'interop') }}");
  assert.equal(rest[0]!.env.ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER,
    '${{ runner.temp }}/phase2-source-consumer');
  const interop = phase2.steps.filter(step => step.run?.includes('scripts/test-installed-local-source-interop.mjs')
    && /matrix\.scope == '(?:interop|source-runs)'/u.test(step.if ?? ''));
  assert.match(phase2.steps[installed]!.run!,
    /node scripts\/build-sdk-package\.mjs --stage "\$consumer\/node_modules\/@actql\/sdk\/internal\/client-observation\.generated\.mjs"/u);
  const savedGeometry = '--saved-result-read-geometry';
  const int64Approval = '--project-model-approval-csv-int64';
  const readOnlyEffect = '--read-only-effect';
  const orderedFileCli = '--ordered-file-model-effect-cli';
  const fileEffectWithUnusedModel = '--file-effect-with-unused-model';
  const orderedFileModelReplyLoss = '--ordered-file-model-reply-loss';
  const pureProjectMock = '--pure-project-mock-infer';
  const shell = workflowCommands(t, ['node', 'npm', 'moon', 'git', 'mkdir']);
  const interopCalls = interop.map(step => {
    assert(phase2.steps.indexOf(step) > installed);
    const revision = 'f'.repeat(40);
    const observed = shell.run(step.run!, {stdout: {git: revision}, env: {TMPDIR: '/case-evidence'}});
    assert.equal(observed.status, 0, observed.stderr);
    const commands = observed.calls.filter(call => call.command !== 'mkdir');
    assert.deepEqual(commands.map(call => call.command), ['git', 'node']);
    assert.deepEqual(commands[0]!.argv, ['rev-parse', 'HEAD']);
    const invocation = commands[1]!.argv;
    assert(invocation.includes(revision));
    const ordinaryOnly = [savedGeometry, int64Approval, readOnlyEffect, orderedFileCli,
      fileEffectWithUnusedModel, orderedFileModelReplyLoss, pureProjectMock].includes(invocation.at(-1)!);
    assert.equal(step.if, ordinaryOnly
      ? "${{ !cancelled() && !inputs.diagnostic_job && steps.install.outcome == 'success' && (matrix.scope == 'all' || matrix.scope == 'interop') }}"
      : step.env?.SOURCE_RUN_SCOPE
        ? rest[0]!.if!.replace("'interop'", "'source-runs'")
        : rest[0]!.if, step.name);
    return invocation;
  });
  const defaultInterop = interopCalls[2]!;
  assert(!defaultInterop.includes('--ordered-file-model-effect'));
  assert(!defaultInterop.includes(orderedFileCli));
  assert(!defaultInterop.includes(orderedFileModelReplyLoss));
  assert(!defaultInterop.includes('--project-model-approval-large-file'));
  assert(!defaultInterop.includes(int64Approval));
  assert(!defaultInterop.includes(readOnlyEffect));
  assert.deepEqual(interopCalls.slice(0, 2), ['cli', 'sdk'].map(entry =>
    [...defaultInterop, '--project-model-approval-large-file', entry]));
  assert.deepEqual(interopCalls.slice(3), [
    [int64Approval],
    [readOnlyEffect],
    ['--terminal-serialization-capacity'],
    [savedGeometry],
    ['--project-file-store'],
    ['--project-file-store', 'listing-publication-capacity'],
    ['--joined-https-model-lease'],
    ['--ordered-file-model-effect'],
    [orderedFileCli],
    [fileEffectWithUnusedModel],
    [orderedFileModelReplyLoss],
    [pureProjectMock],
    ['--ordered-mock-model-effect'],
    ['--ordered-mock-model-effect-three-stage'],
  ].map(caseSelection => [...defaultInterop, ...caseSelection]));
  const composition = jobs['client-packed-composition'];
  const pure = composition.steps.filter(step => step.run?.includes('--model-approval-cli-file-http-pure'));
  assert.equal(pure.length, 1);
  assert.equal(pure[0]!.if, composition.steps.find(step => step.id === 'packed-cli-model-approval')!.if);
  assert.equal(pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI,
    composition.steps.find(step => step.id === 'packed-cli-model-approval')!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  const entryUnknown = composition.steps.filter(step => step.run?.includes('--model-approval-entry-unknown'));
  assert.equal(entryUnknown.length, 1);
  assert.equal(entryUnknown[0]!.if, pure[0]!.if);
  assert.equal(entryUnknown[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI, pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  const nativeStage = composition.steps.findIndex(step => step.id === 'composition-native');
  assert(nativeStage >= 0 && composition.steps.indexOf(entryUnknown[0]!) > nativeStage);
  const timeouts = composition.steps.filter(step => step.run?.includes('--model-approval-response-timeout'));
  assert.equal(timeouts.length, 1);
  assert.equal(timeouts[0]!.if, pure[0]!.if);
  assert.equal(timeouts[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI, pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  assert(composition.steps.indexOf(timeouts[0]!) > nativeStage);
  const deadline = shell.run(timeouts[0]!.run!);
  assert.equal(deadline.status, 0, deadline.stderr);
  assert.deepEqual(deadline.calls.map(call => [call.command, ...call.argv]),
    [['node', 'scripts/test-packed-salesforce-source.mjs', '--model-approval-only', '--model-approval-response-timeout']]);
  const chains = composition.steps.filter(step => step.run?.includes('--source-approval-chain'));
  assert.equal(chains.length, 1);
  assert(composition.steps.indexOf(chains[0]!) > nativeStage);
  assert.equal(chains[0]!.if, pure[0]!.if);
  assert.equal(chains[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI, pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  const chain = shell.run(chains[0]!.run!);
  assert.equal(chain.status, 0, chain.stderr);
  assert.deepEqual(chain.calls.map(call => [call.command, ...call.argv]),
    [['node', 'scripts/test-packed-salesforce-source.mjs', '--source-approval-chain']]);
  const consecutive = composition.steps.filter(step => step.run?.includes('--model-approval-twice'));
  assert.deepEqual(consecutive.flatMap(step => {
    assert(composition.steps.indexOf(step) > nativeStage);
    assert.equal(step.if, pure[0]!.if);
    assert.equal(step.env.ACTQL_TEST_NATIVE_LOCAL_CLI, pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
    const execution = shell.run(step.run!);
    assert.equal(execution.status, 0, execution.stderr);
    return execution.calls.map(call => [call.command, ...call.argv]);
  }), [
    ['--model-approval-cli-site-only', '--model-approval-twice'],
    ['--model-approval-sdk-site-only', '--model-approval-twice'],
    ['--model-approval-sdk-site-only', '--model-approval-twice', '--model-approval-store-capacity'],
  ].map(flags => ['node', 'scripts/test-packed-salesforce-source.mjs', ...flags]));
  const unclassified = '--model-approval-cli-unclassified-site-only';
  const allRuns = Object.values(jobs).flatMap(job => (job.steps ?? []).map(step => step.run)).join('\n');
  for (const selection of [savedGeometry, unclassified, fileEffectWithUnusedModel]) {
    assert.equal(allRuns.split(selection).length - 1, 1, selection);
  }
  const refused = composition.steps.filter(step => step.run?.includes(unclassified));
  assert.equal(refused.length, 1);
  assert(composition.steps.indexOf(refused[0]!) > nativeStage);
  assert.equal(refused[0]!.if, pure[0]!.if);
  assert.equal(refused[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI, pure[0]!.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  const refusal = shell.run(refused[0]!.run!);
  assert.equal(refusal.status, 0, refusal.stderr);
  assert.deepEqual(refusal.calls.map(call => [call.command, ...call.argv]), [
    ['node', 'scripts/test-packed-salesforce-source.mjs', unclassified, '--keep-artifacts'],
  ]);
  const unknownRun = shell.run(entryUnknown[0]!.run!);
  assert.equal(unknownRun.status, 0, unknownRun.stderr);
  assert.equal(unknownRun.calls.length, 1);
  const [{command, argv}] = unknownRun.calls;
  assert.equal(command, 'node');
  assert.equal(argv[0], 'scripts/test-packed-salesforce-source.mjs');
  assert(argv.includes('--model-approval-only'));
  const remote = shell.run(packageScripts['test:remote-site-runtime']);
  assert.equal(remote.status, 0, remote.stderr);
  assert(!remote.calls.some(call => sourceBackedCases.some(file => call.argv.includes(file))));
  const local = shell.run(packageScripts['check:distribution-client']);
  assert.equal(local.status, 0, local.stderr);
  for (const call of [...remote.calls, ...local.calls]) {
    for (const argument of call.argv.filter(value => /^(?:adapters|packages|scripts)\/[\w./-]+\.test\.mjs$/u.test(value))) {
      const module = new URL('../' + argument, import.meta.url);
      const source = new URL('../' + argument.replace(/\.mjs$/u, '.mts'), import.meta.url);
      assert(existsSync(source) || existsSync(module), `Missing test selected by package.json: ${argument}`);
    }
  }
  const steps = jobs['client-distribution'].steps;
  const owner = steps.find(step => step.name === 'Test source-backed distribution contracts')!;
  const observed = shell.run(owner.run!);
  assert.equal(observed.status, 0, observed.stderr);
  for (const file of sourceBackedCases) {
    assert.equal(local.calls.filter(call => call.argv.includes(file)).length, 1);
    assert.equal(observed.calls.flatMap(call => call.argv).filter(arg => arg === file).length, 1);
  }
  const producer = jobs['client-distribution-runtime'];
  const build = producer.steps.find(step => step.id === 'build');
  assert(build?.run);
  const produced = shell.run(build.run);
  assert.equal(produced.status, 0, produced.stderr);
  assert(produced.calls.some(call => call.argv[0] === 'scripts/ci-distribution-runtime.mjs' &&
    call.argv[1] === 'prepare'));
  assert.deepEqual(producer.needs, ['select-targets']);
  for (const consumer of ['client-distribution', 'client-distribution-native', 'client-distribution-callers']) {
    const job = jobs[consumer];
    assert(job.needs.includes('client-distribution-runtime'));
    const download = job.steps.findIndex(step => step.with?.['artifact-ids'] ===
      '${{ needs.client-distribution-runtime.outputs.artifact-id }}');
    const restore = job.steps.findIndex(step => step.id === 'distribution-runtime');
    const adapters = job.steps.findIndex(step => stepCalls(step, 'scripts/build-local-node-adapters.mjs'));
    assert(download >= 0 && download < restore && restore < adapters, consumer);
    assert.equal(job.steps[download].with['merge-multiple'], true, consumer);
    const restored = shell.run(job.steps[restore].run!, {env: {GITHUB_ENV: join(shell.root, 'environment')}});
    assert.equal(restored.status, 0, restored.stderr);
    assert(restored.calls.some(call => call.argv[0] === 'scripts/ci-distribution-runtime.mjs' &&
      call.argv[1] === 'restore'));
    assert(!job.steps.some(step => stepCalls(step, 'scripts/build-runtime-packages.mjs')), consumer);
  }
  const adapters = steps.findIndex(step => stepCalls(step, 'scripts/build-local-node-adapters.mjs'));
  assert(adapters >= 0 && adapters < steps.indexOf(owner));
  assert(jobs.host.needs.includes('native-cli-linux-local'));
  const connectors = jobs['host-connectors'];
  assert.deepEqual(connectors.needs, ['select-targets', 'native-cli-linux-local', 'client-packages']);
  const runtimePreparation = connectors.steps.findIndex(step => step.id === 'host-runtime-preparation');
  const stage = connectors.steps.findIndex(step => step.id === 'connector-local-runtime');
  const shared = connectors.steps.findIndex(step => step.id === 'connector-client-packages');
  const inventory = connectors.steps.findIndex(step => step.run?.includes('npm run check:local-node-source-assets'));
  assert(runtimePreparation >= 0 && runtimePreparation < stage && stage < shared && shared < inventory);
  const staged = connectors.steps[stage];
  assert.equal(staged.uses, './.github/actions/stage-linux-local-runtime');
  for (const member of ['artifact-id', 'artifact-run-id', 'artifact-run-attempt', 'artifact-source-sha', 'manifest-sha256']) {
    assert.equal(staged.with[member], '${{ needs.native-cli-linux-local.outputs.' + member + ' }}');
  }
  assert.equal(connectors.steps[shared].uses, './.github/actions/download-client-packages');
  assert.equal(connectors.steps[shared].with['artifact-id'], '${{ needs.client-packages.outputs.artifact-id }}');
  assert(connectors.steps[shared].if?.includes("steps.connector-local-runtime.outcome == 'success'"));
  assert(connectors.steps[inventory].if?.includes("steps.connector-client-packages.outcome == 'success'"));
  assert(staged.with['test-cli-path']);
  assert.equal(staged.with['test-cli-path'], connectors.steps[inventory].env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  assert(jobs.check.needs.includes('host-connectors'));
  for (const prepare of ['scripts/build-runtime-packages.mjs', 'scripts/build-local-node-adapters.mjs']) {
    const localPrepared = local.calls.findIndex(call => call.argv.includes(prepare));
    for (const file of sourceBackedCases) {
      const localOwner = local.calls.findIndex(call => call.argv.includes(file));
      assert(localPrepared >= 0 && localPrepared < localOwner);
    }
  }
  for (const options of [{draft: false}, {draft: false, focusedTests: {}, focusedChanges: {}},
    {draft: true}, {draft: true, focusedTests: {}, focusedChanges: {}}, {event: 'push'}]) {
    const selection = selectTargets([sourceBackedCases[0]], options as Parameters<typeof selectTargets>[1]);
    const full = options.draft !== true;
    assert.equal(selection.profile, full ? 'full' : 'draft');
    assert.equal(gateJobRequired(selection, 'client-distribution'), full);
    // The prior Host owner and new prepared owner retain the SAME runtime
    // applicability. Draft preparation is not silently promoted to acceptance.
    assert.equal(gateJobRequired(selection, 'host'), full);
    assert.equal(gateJobRequired(selection, 'host-connectors'), full);
    for (const name of ['host', 'client-distribution']) {
    }
    if (full) {
      verifyGate(plan(selection), results(selection), {...context, event: selection.event});
      for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
        assert.throws(() => verifyGate(plan(selection),
          {...results(selection), 'host-connectors': {result}},
          {...context, event: selection.event}));
        assert.throws(() => verifyGate(plan(selection),
          {...results(selection), 'client-distribution': {result}},
          {...context, event: selection.event}));
      }
    }
  }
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

// Execute the workflow step with a private sudo stand-in. The probe observes
// the actual package selection and retry sequence without touching system APT.
function runNobleCryptoStep(job: string, failure: 'none' | 'timeout' | 'update' | 'install', hasFallback: boolean) {
  const step = jobs[job].steps.find(step => step.name === 'Select the original pinned Noble static Crypto inputs');
  assert.equal(step?.['timeout-minutes'], 5);
  assert(step?.run);
  const root = mkdtempSync(join(tmpdir(), 'noble-crypto-step-'));
  try {
    const calls = join(root, 'calls.jsonl');
    const sudo = join(root, 'sudo');
    writeFileSync(join(root, 'package.json'), '{"type":"commonjs"}\n');
    writeFileSync(calls, '');
    writeFileSync(sudo, `#!/usr/bin/env node
const fs = require('node:fs');
const call = process.argv.slice(2);
const prior = fs.readFileSync(process.env.APT_PROBE_CALLS, 'utf8').trim().split('\\n').filter(Boolean).map(line => JSON.parse(line));
const input = call[0] === 'tee' ? fs.readFileSync(0, 'utf8').trim() : null;
fs.appendFileSync(process.env.APT_PROBE_CALLS, JSON.stringify({call, input}) + '\\n');
switch (call[0]) {
  case 'timeout':
    process.exit(process.env.APT_PROBE_FAILURE === 'update' ? 100 :
      process.env.APT_PROBE_FAILURE === 'timeout' && !prior.some(row => row.call[0] === 'timeout') ? 124 : 0);
  case 'grep':
    if (process.env.APT_PROBE_FALLBACK !== 'yes') process.exit(1);
    process.stdout.write('https://archive.ubuntu.com/ubuntu/ priority:2\\n');
    break;
  case 'tee': process.exit(0);
  case 'apt-get': process.exit(process.env.APT_PROBE_FAILURE === 'install' ? 100 : 0);
  default: process.exit(99);
}
`);
    chmodSync(sudo, 0o755);
    const result = spawnSync('bash', ['-e', '-c', step.run], {cwd: new URL('../', import.meta.url),
      encoding: 'utf8', timeout: 10000, env: {...process.env, PATH: [root, dirname(process.execPath), '/usr/bin', '/bin'].join(':'),
        APT_PROBE_CALLS: calls, APT_PROBE_FAILURE: failure, APT_PROBE_FALLBACK: hasFallback ? 'yes' : 'no'}});
    assert.ifError(result.error);
    assert.equal(result.signal, null);
    return {status: result.status, stderr: result.stderr, calls: readFileSync(calls, 'utf8').trim().split('\n')
      .filter(Boolean).map(row => JSON.parse(row) as {call: string[]; input: string | null})};
  } finally {rmSync(root, {recursive: true, force: true});}
}

test('Noble Crypto jobs use Ubuntu-only APT with the same deadline and exact pinned packages', () => {
  const aptConfig = readFileSync(new URL('./ci-ubuntu-apt.conf', import.meta.url), 'utf8');
  assert.match(aptConfig, /^Dir::Etc::sourcelist "\/etc\/apt\/sources\.list\.d\/ubuntu\.sources";$/mu);
  assert.match(aptConfig, /^Dir::Etc::sourceparts "-";$/mu);
  const source = JSON.parse(readFileSync(new URL('../packages/python-local-runtime/native/crypto-component/source.json', import.meta.url), 'utf8'))
    .source_targets['x86_64-unknown-linux-gnu'];
  const pin = ({name, version}: {name: string; version: string}) => `${name}=${version}`;
  for (const [job, verificationTools] of [
    ['native-http', ['gnupg', 'gpgv']],
    ['native-workloads', ['gnupg', 'gpgv']],
    ['native-separated-network', []],
  ] as const) {
    const result = runNobleCryptoStep(job, 'none', true);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.calls.map(({call}) => call[0]), ['timeout', 'apt-get']);
    const [update, install] = result.calls.map(({call}) => call);
    assert.deepEqual(update.slice(-2), ['update', '--error-on=any']);
    assert(Number(update[2].replace(/s$/u, '')) * 2 < 300);
    for (const call of [update, install]) {
      const configuration = call.indexOf('-c');
      assert(configuration > 0);
      assert.equal(call[configuration + 1], 'scripts/ci-ubuntu-apt.conf');
      for (const option of ['Acquire::Retries', 'Acquire::http::Timeout', 'Acquire::https::Timeout']) {
        const value = call.find(argument => argument.startsWith(option + '='));
        assert(value && Number(value.split('=')[1]) > 0, option);
      }
    }
    assert.deepEqual(install.slice(install.indexOf('install') + 1),
      ['--yes', pin(source.package), pin(source.license.package), ...verificationTools]);
  }
});

test('Noble Crypto index retries a timeout through the existing fallback before package installation', () => {
  for (const hasFallback of [true, false]) {
    const result = runNobleCryptoStep('native-workloads', 'timeout', hasFallback);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.calls.map(({call}) => call[0]), hasFallback
      ? ['timeout', 'grep', 'tee', 'timeout', 'apt-get'] : ['timeout', 'grep', 'timeout', 'apt-get']);
    assert.equal(result.calls.find(({call}) => call[0] === 'tee')?.input,
      hasFallback ? 'https://archive.ubuntu.com/ubuntu/ priority:2' : undefined);
  }
});

test('Noble Crypto stops after the second failed index update and preserves install failures', () => {
  const update = runNobleCryptoStep('native-http', 'update', true);
  assert.equal(update.status, 100);
  assert.deepEqual(update.calls.map(({call}) => call[0]), ['timeout', 'grep', 'tee', 'timeout']);
  const install = runNobleCryptoStep('native-http', 'install', true);
  assert.equal(install.status, 100);
  assert.deepEqual(install.calls.map(({call}) => call[0]), ['timeout', 'apt-get']);
});

test('Client Host contract and Python SDK changes retain required cross-target and wheel coverage', () => {
  for (const path of ['spec/contracts/actql-client-host.json',
    'packages/python-sdk/src/actql_sdk/_wire.py']) {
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

test('SQLite binding and its acceptance inputs select actual macOS workloads', () => {
  for (const path of ['packages/sqlite-binding/vendor/sqlite', 'packages/sqlite-binding/src/database_test.mbt',
    'scripts/test-sqlite-binding.py', '.github/actions/test-sqlite-binding/action.yml']) {
    const ready = selectTargets([path], {draft: false});
    assert.equal(ready.macos, true, path);
    assert.equal(scheduled('native-macos-workloads', pythonWheelWorkflowNeeds(ready)), true, path);
    const draft = selectTargets([path], {draft: true});
    assert.equal(scheduled('native-macos-workloads', pythonWheelWorkflowNeeds(draft)), false, path);
  }
});

test('select Mac wheel and workload platforms from affected inputs and event scope', () => {
  const ordinary = ['src/source_frontend/lower.mbt'];
  const loader = ['packages/python-sdk/src/actql_sdk/_connection.py'];
  const releaseVersion = ['scripts/release-version.mts'];
  const physical = ['src/platform_native/sqlite/moon.pkg'];
  const both = ['toolchain.json', 'scripts/ci-python-sdk-wheel.py'];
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
    [both, {draft: true}, false, ['linux-x64', 'darwin-arm64']],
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

test('cross-client changes schedule the hosted Linux consumer and both SDK wheel producers on PRs and pushes', () => {
  const affected = ['scripts/fixtures/python-sdk-native-acceptance.py', '.github/workflows/ci.yml',
    '.github/actions/install-linux-clang/action.yml', 'scripts/ci-install-linux-clang.sh', 'scripts/ci-linux-clang-19.lock',
    'scripts/fixtures/native-local-evidence-binding.mts', 'packages/sdk/fixtures/values.json',
    'packages/python-sdk/src/actql_sdk/client.py', 'packages/native-cli/bin/actql.mjs',
    'src/cmd/native_client/main.mbt', 'adapters/host-node/installed-effect.mts'];
  for (const path of affected) for (const options of [{draft: true}, {draft: false}, {event: 'push'}]) {
    const selection = selectTargets([path], options);
    const needs = {...pythonWheelWorkflowNeeds(selection),
      'native-cli-linux-local': {result: 'success'}, 'python-wheels': {result: 'success'}};
    assert.deepEqual(pythonWheelMatrix(selection).include.map(row => row.platform), ['linux-x64', 'darwin-arm64']);
    for (const job of ['native-cli-linux-local', 'python-wheels', 'python-native-linux']) {
      assert.equal(gateJobRequired(selection, job), true, `${path}: ${job}`);
      assert.equal(scheduled(job, needs), true, `${path}: ${job}`);
    }
    for (const producer of ['native-cli-linux-local', 'python-wheels']) {
      assert.equal(scheduled('python-native-linux', {...needs, [producer]: {result: 'failure'}}), false, producer);
    }
    assert.equal(scheduled('python-native-linux', needs, {}, true), false);
  }
  const unrelated = selectTargets(['scripts/python_interface_inventory.py'], {draft: true});
  assert.equal(gateJobRequired(unrelated, 'python-native-linux'), false);
  assert.deepEqual(pythonWheelMatrix(unrelated).include.map(row => row.platform), ['linux-x64']);
  const fullBranchPush = selectTargets([], {event: 'push'});
  assert.equal(gateJobRequired(fullBranchPush, 'python-native-linux'), true);
  assert.equal(scheduled('python-native-linux', {...pythonWheelWorkflowNeeds(fullBranchPush),
    'native-cli-linux-local': {result: 'success'}, 'python-wheels': {result: 'success'}}), true);
  for (const path of ['src/client_values_host_abi/installed_local_host.mbt',
    'src/platform_native/remote_resident_host/retained_compute.mbt', 'src/remote_site_protocol/dispatch.mbt']) {
    const selection = selectTargets([path], {event: 'push'});
    const needs = {...pythonWheelWorkflowNeeds(selection),
      'native-cli-linux-local': {result: 'success'}, 'python-wheels': {result: 'success'}};
    assert.equal(gateJobRequired(selection, 'python-native-linux'), true, path);
    assert.equal(scheduled('python-native-linux', needs), true, path);
  }
  assert.equal(gateJobRequired(selectTargets(['scripts/unrelated.mts'], {event: 'push'}), 'python-native-linux'), false);
});

test('PR cross-client acceptance packs Node from the admitted Native cohort and uses the ordinary SDK wheel', t => {
  const wheel = jobs['python-wheels'].steps.find(step => step.uses === './.github/actions/test-python-sdk-wheel');
  assert(wheel);
  assert.equal(wheel.with.version, undefined);
  const producer = jobs['native-cli-linux-local'];
  assert(!producer.steps.some(step => step.id === 'python_native_node'));
  const consumer = jobs['python-native-linux'];
  const pack = consumer.steps.find(step => step.id === 'python_native_node');
  assert(pack?.run);
  assert.equal(pack.env.LOCAL_MANIFEST_SHA256, '${{ needs.native-cli-linux-local.outputs.manifest-sha256 }}');
  const fixture = workflowCommands(t, ['node', 'sha256sum']);
  const out = join(fixture.root, 'outputs');
  const parked = fixture.run(pack.run, {env: {LOCAL_MANIFEST_SHA256: 'b'.repeat(64), GITHUB_OUTPUT: out}});
  assert.equal(parked.status, 0, parked.stderr);
  const [staged, maker, digest] = parked.calls;
  assert.deepEqual(staged.argv, ['scripts/stage-node-local-runtime.mjs',
    join(fixture.root, 'python-native/cohorts/release'), 'b'.repeat(64),
    'linux-x64-gnu', 'packages/local-node/_build/local-runtime']);
  assert(maker.argv.includes('scripts/package-release.mjs') && maker.argv.includes('prepare'));
  const document = maker.argv[maker.argv.indexOf('prepare') + 1];
  assert.deepEqual(digest.argv, [join(document, 'release.json')]);
  const renderInputs = (value: string, inputs: Record<string, string>) => value.replace(/\$\{\{\s*(.*?)\s*\}\}/gu,
    (_, key: string) => {assert(Object.hasOwn(inputs, key), key); return inputs[key];});
  const source = 'a'.repeat(40), native = 'b'.repeat(64), node = 'c'.repeat(64);
  const prefix = 'needs.native-cli-linux-local.outputs.';
  const values = {[(prefix + 'artifact-id')]: '11', [(prefix + 'artifact-run-id')]: '21',
    [(prefix + 'artifact-run-attempt')]: '1', [(prefix + 'artifact-source-sha')]: source,
    [(prefix + 'manifest-sha256')]: native, 'steps.python_native_node.outputs.manifest-sha256': node,
    'github.sha': source, 'github.run_id': '21', 'github.run_attempt': '1', 'runner.temp': fixture.root};
  const owner = consumer.steps.find(step => stepCalls(step, 'scripts/native-cli-ci-artifact.mjs'))!;
  const env = Object.fromEntries(Object.entries(owner.env).map(([key, value]) => [key, renderInputs(value, values)]));
  validateNativeCliArtifactInputs(env);
  for (const [key, value] of [['ARTIFACT_SOURCE_SHA', 'd'.repeat(40)], ['ARTIFACT_RUN_ID', '22'],
    ['ARTIFACT_RUN_ATTEMPT', '2']]) assert.throws(() => validateNativeCliArtifactInputs({...env, [key]: value}));
  const download = consumer.steps.find(step => step.with?.['artifact-ids'])!;
  assert.equal(renderInputs(download.with['artifact-ids'], values), env.ARTIFACT_ID);
  const installed = consumer.steps.find(step => step.name === 'Read the same original Runs through the installed Python SDK and Native CLI')!;
  const root = join(fixture.root, 'python-native');
  mkdirSync(root, {recursive: true});
  const result = fixture.run(installed.run!, {env: Object.fromEntries(Object.entries(installed.env)
    .map(([key, value]) => [key, renderInputs(value, values)]))});
  assert.equal(result.status, 0, result.stderr);
  const [child] = result.calls;
  assert(child.argv.includes('scripts/test-native-cli-release-install.mjs'));
  for (const [required, value] of [['--python-sdk-ci', join(root, 'sdk')], [native, node]])
    assert.equal(child.argv[child.argv.indexOf(required) + 1], value);
  const cohort = renderInputs(download.with.path, values);
  assert(child.argv.includes(join(cohort, 'release')) && child.argv.includes(join(cohort, 'node-release')));
  const remote = consumer.steps.find(step => step.uses === './.github/actions/prepare-python-native-test-http')!;
  assert.equal(remote.with.platform, 'linux-x64-gnu');
  assert(child.argv.includes(join(renderInputs(remote.with.destination, values), 'preparation.json')));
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
  const affected = selectTargets(['toolchain.json', 'scripts/ci-python-sdk-wheel.py']);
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

test('ordinary SDK wheel acceptance keeps the exact selected source and both main platforms', () => {
  const selection = selectTargets([], {event: 'workflow_dispatch', mainIntegration: true});
  const job = jobs['python-wheels'];
  const step = job.steps.find(candidate => candidate.uses === './.github/actions/test-python-sdk-wheel');
  assert(step);
  assert.deepEqual(job.needs, ['select-targets']);
  assert.equal(step.with.source, '${{ github.sha }}');
  assert.deepEqual(pythonWheelMatrix(selection).include.map(row => row.platform), ['linux-x64', 'darwin-arm64']);
  const needs = results(selection);
  assert.doesNotThrow(() => verifyGate(plan(selection), needs, {...context, event: 'workflow_dispatch'}));
  for (const {platform} of pythonWheelMatrix(selection).include) {
    const missing = structuredClone(needs);
    delete missing['python-wheels']!.outputs![platform];
    assert.throws(() => verifyGate(plan(selection), missing, {...context, event: 'workflow_dispatch'}), new RegExp(platform));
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
  const platforms = pythonWheelMatrix(selectTargets([], {event: 'push'})).include;
  assert.deepEqual(platforms.map(row => row.platform).sort(), ['darwin-arm64', 'linux-x64']);
  const expected = {'darwin-arm64': ['macos-15', 'Darwin', 'arm64'],
    'linux-x64': ['ubuntu-24.04', 'Linux', 'x86_64']};
  const admission = job.steps.find(step => step.env?.EXPECTED_SYSTEM);
  assert(admission);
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
    for (const overrides of [{OBSERVED_SYSTEM: 'foreign'}, {OBSERVED_ARCHITECTURE: 'foreign'}])
      assert.notEqual(invoke(overrides).status, 0);
  }
  const receipt = job.steps.find(step => step.id === 'wheel-acceptance');
  const accepted = job.steps.find(step => step.uses === './.github/actions/test-python-sdk-wheel');
  assert(accepted && receipt && job.steps.indexOf(accepted) < job.steps.indexOf(receipt));
  for (const {platform} of platforms) {
    const output = join(root, platform);
    const result: SpawnSyncReturns<string> = spawnSync('/bin/bash', ['-eu', '-c', receipt.run!], {cwd, encoding: 'utf8',
      env: {WHEEL_PLATFORM: platform, GITHUB_SHA: revision.stdout.trim(), GITHUB_OUTPUT: output}});
    assert.equal(result.status, 0, result.stderr?.toString());
    assert.equal(readFileSync(output, 'utf8'), `${platform}=${revision.stdout.trim()}\n`);
  }
  const retention = job.steps.find(step => step.name === 'Retain the exact accepted SDK wheel');
  assert(retention && job.steps.indexOf(retention) < job.steps.indexOf(receipt));
});

test('Draft normal Python and CI changes automatically select real wheel acceptance without Ready', () => {
  for (const path of ['.github/workflows/ci.yml', '.github/actions/test-python-sdk-wheel/action.yml',
    'scripts/ci-targets.mjs', 'scripts/release-version.mts', 'scripts/ci-python-sdk-wheel.py',
    'scripts/fixtures/python-sdk-installed-https.py', 'scripts/fixtures/python-client-types.py',
    'scripts/python_sdk_release.py', 'scripts/python_interface_inventory.py',
    'package.json', 'packages/python-sdk/src/example.py']) {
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
    'packages/node-sdk/index.mjs', 'scripts/unrelated.mjs', 'packages/python-sdk-other/test.py',
    'packages/python-local-runtime/new.py', 'packages/python-product/pyproject.toml']) {
    assert.equal(pythonWheelAcceptanceRequired(selectTargets([path], {draft: true})), false, path);
  }
  for (const paths of [[], null, ['../invalid']]) {
    assert.equal(pythonWheelAcceptanceRequired(selectTargets(paths, {draft: true})), true);
  }
  assert.equal(pythonWheelAcceptanceRequired(maintenanceSelection(['docs/development.md'])), false);
});

test('deleted or renamed Python inputs remain in the tested merge diff and select acceptance', () => {
  for (const paths of [['scripts/ci-python-sdk-wheel.py'],
    ['scripts/ci-python-sdk-wheel.py', 'scripts/renamed-wheel-acceptance.py'],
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
    'vendor/duckdb/2.0.1/duckdb.h', 'proofs/relation-pipeline/run.mts', 'proofs/relation-pipeline/harness.mbt',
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
    'packages/python-sdk/src/actql_sdk/_async.py', 'scripts/new-tool.mts', 'scripts/owned-scratch.test.mts',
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
    ['pull_request', 'vendor/duckdb/2.0.1/duckdb.h', true],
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
    'spec/contracts/example.json', 'portability/corpus/bound-join.json', 'release/policy.json', 'vendor/duckdb/2.0.1/duckdb.h',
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
  // The aggregate receives the actual skipped product outcomes on a tooling run.
  const needs = (profile: string): GateNeeds => ({
    ...Object.fromEntries(Object.keys(jobs).map(name => [name, {result: 'skipped', outputs: {}}])),
    'select-targets': {result: 'success', outputs: {profile, deep_proofs: 'true',
      targets: '["js"]', macos: 'false', python_wheels: 'false'}}});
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
  assert(gateJobs.includes('health-quick'));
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
  const retained = jobs.host.steps.find(step => step.name === 'Test bounded retained storage and publication');
  for (const target of ['src/platform_native/retained_task_file/file_js_wbtest.mbt',
    'src/remote_coordinator_abi/retained_file_fixture_wbtest.mbt',
    'adapters/host-common/publication-contract-control.fixture.test.mjs']) {
    assert(pkg.scripts['check:retained-boundary'].includes(target));
    assert(retained?.run?.includes(target));
  }
  assert(pkg.scripts['check:distribution-client'].includes('scripts/owned-scratch.test.mjs'));
  assert.doesNotMatch(pkg.scripts['check:spec-after-preflight'], /(?:^|&& )node --test(?:$| &&)/u);
  const callers = jobs['client-distribution-callers'].steps;
  assert(callers.some(step => step.run?.includes('preparation-journal-failure-public.test.mjs')));
  assert(callers.every(step => step.run?.trim() !== 'node scripts/local-checks.mjs test node --'));
  const scratch = jobs.lint.steps.find(step => step.run === 'node --test scripts/owned-scratch.test.mjs');
  for (const profile of ['full', 'maintenance', 'focused-tests']) assert.equal(draftStepEnabled(scratch!, profile), true);
  for (const profile of ['draft', 'draft-focused', 'documentation']) assert.equal(draftStepEnabled(scratch!, profile), false);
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
