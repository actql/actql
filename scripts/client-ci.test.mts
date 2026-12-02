// Scheduling contract for the split Client gate. These are the existing
// acceptance commands, not a replacement acceptance oracle.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import './two-source-optional-effect.test.mjs';
import './composition-release-input.test.mjs';
import './table-ctas-result-controls.test.mjs';
import './packed-original-submission-callers.test.mjs';
import './record-approval-workflow.test.mjs';
import './record-approval-ci-input.test.mjs';
import './hubspot-oauth-operator.test.mjs';
import {parse} from 'yaml';
import {parse as parseJavaScript, type AnyNode, type AwaitExpression, type CallExpression,
  type ForOfStatement, type VariableDeclaration, type VariableDeclarator, type ExpressionStatement,
  type Identifier, type Literal, type MemberExpression, type ObjectExpression, type Property, type TemplateLiteral} from 'acorn';
import {runRestActualCommon} from './ci-rest-actual-common.mjs';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';
import {lockedClientTransport} from './prepare-packed-client-install-cache.mjs';
import {packedRecordApprovalInvocation, stagePackedRecordApprovalFixtures} from './record-approval-ci-input.mjs';
import {optionalEffectCases} from './fixtures/two-source-optional-effect.mjs';
import {compositionProgram, compositionTemplate, compositionExpectations, compositionText, compositionTextTemplate,
  publicFixtureEnvironment} from
  './fixtures/composed-infer-effect-input.mjs';
import {configuration as inferConfiguration, canonical as inferCanonical, cid as inferCid} from
  './fixtures/installed-infer-fixture.mjs';
import {selectInstalledHostEnvironment, selectInstalledLocalMaterializationEnvironment} from
  '../adapters/host-node/installed-host-policy.mjs';
import {composeInstalledCheckEnvironment} from '../adapters/host-node/installed-check-environment.mjs';
import {contentCid} from '../adapters/host-node/local-account-config.mjs';
import {clientCheckSourceEnvironment} from '../adapters/host-node/fixtures/client-check-source-environment.mjs';
import {inferPreparationFailureData, inferDispatchFailureData, inferTerminalFailureData,
  createInferFailureObserver, withEffectFixturePreparationDiagnostic, waitForPackedCompositionCheckpoint}
  from './fixtures/packed-infer-preparation-diagnostic.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {machineCid} from './actql-spec-family.mjs';
import {checkpointObservationSchedule, checkpointObservationRecord, checkpointFailureData,
  checkpointDispatchFailureData, createCheckpointFaultObserver, createCheckpointDispatchObserver,
  closeCheckpointClient} from './fixtures/checkpoint-observation.mjs';

type WorkflowStep = {
  id?: string; name?: string; run?: string; uses?: string; if?: string; shell?: string;
  env?: NodeJS.ProcessEnv; with?: Record<string, string>; 'continue-on-error'?: boolean; 'timeout-minutes'?: number;
};
type MatrixEntry = {script: string; mutation?: string};
type WorkflowJob = {if?: string; name?: string; needs?: string[]; steps: WorkflowStep[];
  outputs?: Record<string, string>; env?: NodeJS.ProcessEnv; 'runs-on'?: string | string[];
  'timeout-minutes'?: number; 'continue-on-error'?: boolean;
  strategy?: {matrix: {include: MatrixEntry[]; node?: string[]; group?: string[]}; 'fail-fast'?: boolean}};
type HookFault = Error & {code?: string; cause?: unknown; primaryCode?: string};
type SerializedEvent = Record<string, unknown>;
type CheckpointRecords = Parameters<typeof checkpointObservationRecord>[0];
type LocalPolicyRuntime = Parameters<typeof selectInstalledLocalMaterializationEnvironment>[0];
type FixturePolicyRuntime = Pick<LocalPolicyRuntime, 'clientProgramCheckEnvironment'> & Partial<LocalPolicyRuntime>;
type CompositionExpectation = typeof compositionExpectations & {
  sourceReadSessions: readonly number[]; effectWriteCounts: readonly number[]; restartBoundaries: readonly string[];
};
type RestRunOptions = Parameters<NonNullable<NonNullable<Parameters<typeof runRestActualCommon>[0]>['run']>>[2];
type SdkFixtureConnect = typeof import('../packages/sdk/host-port.mjs').connectInProcess;
type SyncFixtureConnect = (options: Parameters<SdkFixtureConnect>[0], transport: {
  perform(operation: string, request: TakenHostRequest): unknown;
}) => ReturnType<SdkFixtureConnect>;
type TakenHostRequest = Readonly<{ref?: unknown; attemptRef?: unknown; requestName?: string; intentCid?: string;
  cancelId?: string; expectedRevision?: number; submissionRef?: unknown}>;
type Workflow = {jobs: Record<string, WorkflowJob>};
type ScriptSelection = readonly string[];

const root = fileURLToPath(new URL('../', import.meta.url));
const {jobs} = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
const normal = "${{ github.event.repository.visibility == 'public' && toJSON(github.event.repository.private) == 'false' && !inputs.performance_matrix && !inputs.packed_query_evidence_probe && needs.select-targets.outputs.profile == 'full' }}";
const groups = ['client-packages', 'client-supported-versions', 'client-distribution', 'client-distribution-callers', 'client-distribution-mutations', 'client-distribution-packed', 'client-packed', 'client-packed-composition', 'client-salesforce', 'client-model-packed'];
// Mutation checks run on schedule and manual dispatch only; the aggregate does not wait for them.
const scheduledOnly = 'client-distribution-mutations';
const acceptanceGroups = [...groups.slice(0, 6), 'native-cli-installed', 'client-packed', 'client-packed-query-native', ...groups.slice(7)]
  .filter(name => name !== scheduledOnly);
const consumers = ['client-distribution', 'client-distribution-callers',
  'client-distribution-mutations', 'client-distribution-packed', 'client-packed', 'client-packed-composition', 'client-model-packed'];
const runs = (name: string) => jobs[name].steps.filter(step => step!.run!).flatMap(step => {
  const command = step!.run!!.trim();
  if (name !== 'client-distribution-mutations' || !command.includes('${{ matrix.script }}')) return [command];
  return jobs[name].strategy!.matrix.include.map(({script}) => command.replace('${{ matrix.script }}', script));
});
const run = (script: string, env: NodeJS.ProcessEnv) => spawnSync('bash', ['-eo', 'pipefail', '-c', script], {
  cwd: root, env: {...process.env, ...env}, encoding: 'utf8',
});

for (const status of [0, 73]) test(`normal provider owner ${status === 0 ? 'continues after' : 'refuses'} its original recipe type gate`, t => {
  const recipe = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts['check:provider-ai-sdk'];
  const directory = mkdtempSync(join(tmpdir(), 'actql-provider-ci-types-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  mkdirSync(bin);
  const callsPath = join(directory, 'calls.txt');
  for (const executable of ['tsc', 'node']) writeFileSync(join(bin, executable),
    `#!/bin/sh\nprintf 'exec:${executable}\\n' >> "$ACTQL_CI_CALLS"\nprintf '%s\\n' "$@" >> "$ACTQL_CI_CALLS"\n` +
    (executable === 'tsc' ? 'exit "$ACTQL_CI_TYPE_STATUS"\n' : ''), {mode: 0o755});
  const result = spawnSync('/bin/sh', ['-c', recipe], {cwd: root, encoding: 'utf8', timeout: 3000,
    env: {...process.env, PATH: bin, ACTQL_CI_CALLS: callsPath, ACTQL_CI_TYPE_STATUS: String(status)}});
  assert.equal(result.error, undefined); assert.equal(result.signal, null);
  assert.equal(result.status, status, result.stderr);
  const calls = readFileSync(callsPath, 'utf8').trim().split('\n');
  assert.equal(calls[0], 'exec:tsc');
  const nodeIndex = calls.indexOf('exec:node');
  const typeArguments = calls.slice(1, nodeIndex === -1 ? calls.length : nodeIndex);
  for (const required of ['--noEmit', '--strict']) assert(typeArguments.includes(required), required);
  for (const file of ['packages/provider-ai-sdk/original-recipe.typecheck.mts',
    'packages/provider-ai-sdk/normal-entry.typecheck.mts'])
    assert.equal(typeArguments.filter(value => value === file).length, 1, file);
  assert.equal(calls.filter(value => value === 'exec:node').length, status === 0 ? 1 : 0);
  if (status === 0) {
    assert(calls.includes('scripts/local-checks.mjs') && calls.includes('--expose-gc'));
    assert(calls.some(value => value.startsWith('packages/provider-ai-sdk/') && value.endsWith('.test.mjs')));
  }
  assert.equal(jobs['client-distribution'].steps.filter(step => step!.run! === 'npm run check:provider-ai-sdk').length, 1);
});

test('shared Host preparation builds its original Common and signing checkpoint entry once before consumers', t => {
  const preparation = jobs.host.steps.find(step => step.id === 'host-runtime-preparation');
  const directory = mkdtempSync(join(tmpdir(), 'actql-host-preparation-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true}));mkdirSync(bin);
  const calls = join(directory, 'calls');
  writeFileSync(join(bin, 'moon'), '#!/bin/sh\nprintf "%s\\n" "$@" >> "$CALLS"\nexit "$CHECKPOINT_STATUS"\n', {mode: 0o755});
  for (const status of [0, 73]) {
    writeFileSync(calls, '');
    const result = spawnSync('/bin/bash', ['-eo', 'pipefail', '-c', preparation!.run!], {
      cwd: root, encoding: 'utf8', timeout: 3000,
      env: {...process.env, PATH: bin, CALLS: calls, CHECKPOINT_STATUS: String(status)},
    });
    assert.equal(result.error, undefined);assert.equal(result.signal, null);assert.equal(result.status, status);
    const args = readFileSync(calls, 'utf8').trim().split('\n');
    assert.equal(args.filter(value => value === 'build').length, 1);
    assert.equal(args[args.indexOf('--target') + 1], 'js');assert(args.includes('--release'));
    for (const entry of ['src/connectors_builtin_node', 'src/checkpoint_runtime_node'])
      assert.equal(args.filter(value => value === entry).length, 1, entry);
  }
  for (const file of ['adapters/host-node/infer-original-http-common.test.mjs',
    'adapters/host-node/model-task-candidate-binding.actual.test.mjs', 'scripts/ci-rest-actual-common.mjs']) {
    const selected = jobs.host.steps.filter(step => step.run?.split(/\s+/u).includes(file));
    assert.equal(selected.length, 1);
    assert.notEqual(selected[0]['continue-on-error'], true);
    const expression = selected[0].if!.slice(3, -3)
      .replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, name) => `steps[${JSON.stringify(name)}]`);
    for (const outcome of ['success', 'failure', 'cancelled', 'skipped']) for (const cancelled of [false, true])
      assert.equal(runInNewContext(expression, {cancelled: () => cancelled,
        steps: {'host-runtime-preparation': {outcome}}}), outcome === 'success' && !cancelled);
  }
});

test('catalogue compiled projection requires the same prepared Host namespace and one bounded selection', () => {
  const file = 'adapters/local-node/declared-project-catalog.actual.test.mjs';
  const steps = jobs.host.steps;
  const selected = steps.filter(step => step.run?.split(/\s+/u).includes(file));
  assert.equal(selected.length, 1);
  const [gate] = selected, preparation = steps.find(step => step.id === 'host-runtime-preparation');
  assert(steps.indexOf(preparation!) < steps.indexOf(gate!));
  assert.notEqual(gate['continue-on-error'], true);
  const namespace = '${{ github.workspace }}/_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
  const checkNamespace = (env: NodeJS.ProcessEnv) => {
    assert.equal(env.ACTQL_TEST_PROJECT_PROFILE_RUNTIME, namespace);
    assert.equal(env.ACTQL_TEST_PROJECT_PROFILE_RUNTIME, env.ACTQL_TEST_PUBLIC_MODEL_TASK_RUNTIME);
    assert.equal(env.ACTQL_TEST_PROJECT_PROFILE_RUNTIME, env.ACTQL_METADATA_COMMON_RUNTIME);
  };
  checkNamespace(gate!.env!!);
  for (const runtime of [undefined, '', '/foreign/installed-mock.js'])
    assert.throws(() => checkNamespace({...gate!.env!, ACTQL_TEST_PROJECT_PROFILE_RUNTIME: runtime}));
  const expression = gate!.if!!.slice(3, -3)
    .replace(/steps\.([a-z][a-z0-9-]*)/gu, (_, name) => `steps[${JSON.stringify(name)}]`);
  for (const outcome of ['success', 'failure', 'cancelled', 'skipped']) for (const cancelled of [false, true])
    assert.equal(runInNewContext(expression, {cancelled: () => cancelled,
      steps: {'host-runtime-preparation': {outcome}}}), outcome === 'success' && !cancelled);
  const command = gate!.run!!.split('\n').find(line => line.includes(file));
  const args = command!.match(/'[^']*'|\S+/gu)!.map(value => value.replace(/^'|'$/gu, ''));
  assert.equal(args.filter(arg => arg === file).length, 1);
  assert(args.includes('scripts/local-checks.mjs') && args.includes('test') && args.includes('node'));
  assert.equal(args[args.indexOf('--test-name-pattern') + 1], '^declared catalogue Common projection binds');
  const seconds = Number(args[args.indexOf('--timeout-seconds') + 1]);
  const grace = Number(args[args.indexOf('--kill-grace-seconds') + 1]);
  assert(Number.isFinite(seconds) && seconds > 0 && Number.isFinite(grace) && grace > 0);
  assert(seconds + grace <= jobs.host['timeout-minutes']! * 60);
  assert.equal(steps.filter(step => step.run?.includes('moon build') &&
    step!.run!.includes('src/connectors_builtin_node')).length, 1);
});

test('catalogue compiled projection cannot hide a preceding or selected consumer failure', t => {
  const file = 'adapters/local-node/declared-project-catalog.actual.test.mjs';
  const gate = jobs.host.steps.find(step => step.run?.split(/\s+/u).includes(file));
  const directory = mkdtempSync(join(tmpdir(), 'actql-catalogue-common-ci-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true}));mkdirSync(bin);
  const calls = join(directory, 'calls.jsonl');
  writeFileSync(join(bin, 'node'), '#!' + process.execPath + '\n' +
    'const fs = require("node:fs"), args = process.argv.slice(2);\n' +
    'const role = args.includes(' + JSON.stringify(file) + ') ? "catalogue" : ' +
      'args.includes("scripts/ci-rest-actual-common.mjs") ? "rest" : "model";\n' +
    'fs.appendFileSync(process.env.CALLS, JSON.stringify({role, runtime:process.env.ACTQL_TEST_PROJECT_PROFILE_RUNTIME})+"\\n");\n' +
    'process.exit(role === process.env.FAIL_ROLE ? 73 : 0);\n', {mode: 0o755});
  for (const failed of ['', 'model', 'rest', 'catalogue']) {
    writeFileSync(calls, '');
    const result = run(gate!.run!, {PATH: bin + ':' + process.env.PATH, CALLS: calls, FAIL_ROLE: failed,
      ACTQL_TEST_PROJECT_PROFILE_RUNTIME: '/original/host/connectors_builtin_node.js'});
    assert.equal(result.error, undefined);assert.equal(result.signal, null);
    assert.equal(result.status, failed ? 73 : 0, result.stderr);
    const observed = readFileSync(calls, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    assert.deepEqual(observed.map(row => row.role), failed === 'model' ? ['model'] :
      failed === 'rest' ? ['model', 'rest'] : ['model', 'rest', 'catalogue']);
    assert(observed.every(row => row.runtime === '/original/host/connectors_builtin_node.js'));
  }
});

test('the original Model HTTP Common suite keeps whole-file coverage after the sole prepared Host and SDK', t => {
  const steps = jobs.host.steps;
  const common = 'adapters/host-node/infer-original-http-common.test.mjs';
  const selected = steps.filter(step => step.run?.split(/\s+/u).includes(common));
  assert.equal(selected.length, 1);
  const [gate] = selected;
  const preparation = steps.find(step => step.id === 'host-runtime-preparation');
  assert(steps.indexOf(preparation!) < steps.indexOf(gate!));
  assert.equal(gate!.if!, "${{ !cancelled() && steps.host-runtime-preparation.outcome == 'success' }}");
  assert.equal(gate['continue-on-error'], undefined);
  assert.equal(steps.filter(step => step.run?.includes('moon build') && step!.run!.includes('src/connectors_builtin_node')).length, 1);
  const commands = [
    'npm ci --prefix packages/provider-ai-sdk --ignore-scripts --legacy-peer-deps',
    'node scripts/build-local-node-adapters.mjs --stage-host-model-http-test',
    'node scripts/local-checks.mjs test node --timeout-seconds 180 --kill-grace-seconds 5 -- ' + common,
  ];
  assert.deepEqual(gate!.run!.trim().split('\n'), commands);
  assert(185 <= jobs.host['timeout-minutes']! * 60);
  const directory = mkdtempSync(join(tmpdir(), 'actql-normal-model-ci-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true})); mkdirSync(bin);
  const calls = join(directory, 'calls');
  writeFileSync(join(bin, 'npm'), '#!/bin/sh\nprintf "npm %s\\n" "$*" >> "$ACTQL_CI_CALLS"\n' +
    'exit "$ACTQL_CI_NPM_STATUS"\n', {mode: 0o755});
  writeFileSync(join(bin, 'node'), '#!/bin/sh\nprintf "node %s\\n" "$*" >> "$ACTQL_CI_CALLS"\n' +
    'if [ "$2" = "--stage-host-model-http-test" ]; then exit "$ACTQL_CI_STAGE_STATUS"; fi\n' +
    'exit "$ACTQL_CI_TEST_STATUS"\n', {mode: 0o755});
  for (const [npmStatus, stageStatus, testStatus] of [[73, 0, 0], [0, 74, 0], [0, 0, 75], [0, 0, 0]]) {
    writeFileSync(calls, '');
    const result = spawnSync('/bin/bash', ['-eo', 'pipefail', '-c', gate!.run!], {cwd: root,
      env: {...process.env, PATH: bin, ACTQL_CI_CALLS: calls,
        ACTQL_CI_NPM_STATUS: String(npmStatus), ACTQL_CI_STAGE_STATUS: String(stageStatus),
        ACTQL_CI_TEST_STATUS: String(testStatus)},
      encoding: 'utf8', timeout: 3000});
    assert.equal(result.error, undefined); assert.equal(result.signal, null);
    assert.equal(result.status, npmStatus || stageStatus || testStatus);
    assert.deepEqual(readFileSync(calls, 'utf8').trimEnd().split('\n'), commands.slice(0, npmStatus ? 1 : stageStatus ? 2 : 3));
  }
});

test('Host configuration controls share the prepared original Common and Resource prerequisite', () => {
  const host = jobs.host, steps = host.steps;
  const preparation = steps.find(step => step.id === 'host-runtime-preparation');
  const selected = steps.filter(step => step.run?.split(/\s+/u)
    .includes('adapters/host-node/model-task-candidate-binding.actual.test.mjs'));
  assert.equal(selected.length, 1);
  const [gate] = selected, args = gate!.run!!.split(/\s+/u);
  for (const file of ['adapters/host-node/installed-project-model-task-funding.actual.test.mjs',
    'adapters/host-node/account-construction.test.mjs',
    'adapters/host-node/installed-model-configuration.test.mjs',
    'adapters/host-node/model-task-candidate-binding.actual.test.mjs']) {
    assert.equal(args.filter(value => value === file).length, 1, file);
    assert.equal(steps.filter(step => step.run?.split(/\s+/u).includes(file)).length, 1, file);
  }
  assert(args.includes('scripts/local-checks.mjs'));
  assert.equal(gate['continue-on-error'], undefined);
  assert(gate!.if!.includes("steps.host-runtime-preparation.outcome == 'success'"));
  assert(steps.indexOf(preparation!) < steps.indexOf(gate!));
  assert.equal(steps.filter(step => step.run?.includes('moon build') &&
    step!.run!.includes('src/connectors_builtin_node')).length, 1);
  const runtime = gate!.env!.ACTQL_TEST_PUBLIC_MODEL_TASK_RUNTIME;
  assert(runtime!.startsWith('${{ github.workspace }}/_build/js/release/build/'));
  assert.equal(gate!.env!.ACTQL_TEST_BOUND_CONSTRUCTION_RUNTIME, runtime);
});

for (const status of [0, 73]) test(`REST compiled-boundary runner preserves ${status === 0 ? 'success' : 'failure'} and the original Common input`, () => {
  const env = Object.freeze({ACTQL_METADATA_COMMON_RUNTIME: '/original/host/connectors_builtin_node.js'});
  const calls: {kind: string; args: readonly string[]; options: RestRunOptions}[] = [];
  assert.equal(runRestActualCommon({env, run: (kind, args, options) => {
    calls.push({kind, args, options});return status;
  }}), status);
  assert.equal(calls.length, 1);
  const [{kind, args, options: passedOptions}] = calls;
  const options = passedOptions!;
  assert.equal(kind, 'node');
  assert.equal(args.filter((arg: string) => arg === 'adapters/host-node/rest-source-page-typed.test.mjs').length, 1);
  const pattern = args[args.indexOf('--test-name-pattern') + 1];
  assert.equal(pattern, '^REST actual (?:Common|checked GET capacity preserves original reference Options$)');
  const source = parseJavaScript(readFileSync(join(root, 'adapters/host-node/rest-source-page-typed.test.mjs'), 'utf8'),
    {ecmaVersion: 'latest', sourceType: 'module'});
  const selected = source.body.flatMap(node => {
    const call = node.type === 'ExpressionStatement' ? node.expression : undefined;
    return call?.type === 'CallExpression' && call.callee.type === 'Identifier' && (call.callee as Identifier).name === 'test' &&
      typeof (call.arguments[0] as Literal | undefined)?.value === 'string' ? [(call.arguments[0] as Literal).value as string] : [];
  }).filter(name => new RegExp(pattern, 'u').test(name));
  assert.deepEqual(selected, [
    'REST actual checked GET capacity preserves original reference Options',
    'REST actual Common cursor boundary keeps empty Unicode EOF and original progress',
    'REST actual Common cursor capacity uses the original domain representation',
    'REST actual Common codec identity capacity retains the same request',
  ]);
  assert.equal(options.expectedTests, selected.length);
  assert(options.timeout! > 0 && options.timeout! <= 120000);
  assert.equal(options.cwd, root);assert.equal(options.env, env);
});

test('REST compiled-boundary runner cannot turn absent or relative Common input into skipped acceptance', () => {
  for (const runtime of [undefined, '', 'relative/Common.js']) {
    let calls = 0;
    assert.throws(() => runRestActualCommon({env: {ACTQL_METADATA_COMMON_RUNTIME: runtime},
      run: () => {calls++;return 0;}}), /original prepared Host Common/u);
    assert.equal(calls, 0);
  }
});

test('Host REST controls reuse the Model Common build and cannot run after the preceding gate fails', t => {
  const steps = jobs.host.steps;
  const gates = steps.filter(step => step.run?.split(/\s+/u).includes('scripts/ci-rest-actual-common.mjs'));
  assert.equal(gates.length, 1);
  const [gate] = gates, preparation = steps.find(step => step.id === 'host-runtime-preparation');
  assert(steps.indexOf(preparation!) < steps.indexOf(gate!));
  assert(gate!.if!.includes("steps.host-runtime-preparation.outcome == 'success'"));
  assert.equal(gate['continue-on-error'], undefined);
  assert.equal(gate!.env!.ACTQL_METADATA_COMMON_RUNTIME, gate!.env!.ACTQL_TEST_PUBLIC_MODEL_TASK_RUNTIME);
  assert.equal(gate!.env!.ACTQL_METADATA_COMMON_RUNTIME, gate!.env!.ACTQL_TEST_BOUND_CONSTRUCTION_RUNTIME);
  assert(gate!.env!.ACTQL_METADATA_COMMON_RUNTIME!.endsWith('/connectors_builtin_node/connectors_builtin_node.js'));
  assert.equal(steps.filter(step => step.run?.includes('moon build') &&
    step!.run!.includes('src/connectors_builtin_node')).length, 1);
  const directory = mkdtempSync(join(tmpdir(), 'actql-rest-common-ci-')), bin = join(directory, 'bin');
  t.after(() => rmSync(directory, {recursive: true, force: true}));mkdirSync(bin);
  const callsPath = join(directory, 'calls.txt');
  writeFileSync(join(bin, 'node'), `#!${process.execPath}\n` +
    "const {appendFileSync} = require('node:fs');\n" +
    "const args = process.argv.slice(2);\n" +
    "appendFileSync(process.env.ACTQL_CI_CALLS, JSON.stringify(args) + '\\n');\n" +
    "if (args.includes(process.env.ACTQL_CI_FAIL_INPUT)) process.exit(73);\n", {mode: 0o755});
  const modelFile = 'adapters/host-node/installed-project-model-task-funding.actual.test.mjs';
  const restScript = 'scripts/ci-rest-actual-common.mjs';
  const catalogueFile = 'adapters/local-node/declared-project-catalog.actual.test.mjs';
  for (const failedInput of ['', modelFile, restScript, catalogueFile]) {
    writeFileSync(callsPath, '');
    const result = run(gate!.run!, {PATH: bin + ':' + process.env.PATH,
      ACTQL_CI_CALLS: callsPath, ACTQL_CI_FAIL_INPUT: failedInput});
    assert.equal(result.error, undefined);assert.equal(result.signal, null);
    assert.equal(result.status, failedInput ? 73 : 0, result.stderr);
    const calls = readFileSync(callsPath, 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const selected = (input: string) => calls.filter(args => args.includes(input));
    assert.equal(selected(modelFile).length, 1);
    assert.equal(selected(restScript).length, failedInput === modelFile ? 0 : 1);
    assert.equal(selected(catalogueFile).length,
      failedInput === modelFile || failedInput === restScript ? 0 : 1);
    assert.equal(selected(modelFile)[0][0], 'scripts/local-checks.mjs');
    assert.equal(calls[0], selected(modelFile)[0]);
    if (selected(restScript).length) assert.equal(calls[1], selected(restScript)[0]);
    if (selected(catalogueFile).length) {
      assert.equal(selected(catalogueFile)[0][0], 'scripts/local-checks.mjs');
      assert.equal(calls.at(-1), selected(catalogueFile)[0]);
    }
  }
});

test('packed INFER original preparation evidence excludes opaque values getters and proxy traps', () => {
  const project = inferPreparationFailureData;
  let getterReads = 0;
  const cause = {$tag: 3};
  Object.defineProperty(cause, 'message', {get() {getterReads++; throw new Error('private');}});
  const detail = {boundary: 'model_execution', code: 'MoonBitHostFailure', typedCause: 'InvalidInput',
    cause, privateInput: 'never disclose'};
  assert.deepEqual(project(detail), {boundary: 'model_execution', code: 'MoonBitHostFailure',
    typedCause: 'InvalidInput', issueTag: 3});
  assert(Object.isFrozen(project(detail)));
  const accessor = {boundary: 'model_provider'};
  for (const key of ['code', 'typedCause', 'cause']) Object.defineProperty(accessor, key,
    {get() {getterReads++; throw new Error('private');}});
  assert.deepEqual(project(accessor), {boundary: 'model_provider'});
  const proxy = new Proxy({}, {get() {getterReads++; throw new Error('private');},
    getOwnPropertyDescriptor() {getterReads++; throw new Error('private');}});
  assert.equal(project(proxy), undefined);
  assert.deepEqual(project({boundary: 'model_provider', cause: proxy}), {boundary: 'model_provider'});
  assert.equal(project({boundary: 'private-business-input'}), undefined);
  assert.deepEqual(project({boundary: 'model_execution', code: 'not a typed code',
    typedCause: 'x'.repeat(129), cause: {$tag: -1}}), {boundary: 'model_execution'});
  assert.equal(getterReads, 0);
});

test('packed INFER dispatch evidence retains only original code and tags without observing opaque fields', () => {
  const project = inferDispatchFailureData;
  let reads = 0;
  const detail = {code: 'MoonBitHostFailure', primaryCode: 'NodeManagedRunRuntimeUnavailable',
    issueTag: 7, nestedIssueTag: 2, ref: {private: true}, input: 'never disclose'};
  for (const key of ['message', 'stack', 'cause']) Object.defineProperty(detail, key,
    {get() {reads++; throw new Error('private');}});
  assert.deepEqual(project(detail), {code: 'MoonBitHostFailure',
    primaryCode: 'NodeManagedRunRuntimeUnavailable', issueTag: 7, nestedIssueTag: 2});
  assert(Object.isFrozen(project(detail)));
  const accessors = {};
  for (const key of ['code', 'primaryCode', 'issueTag', 'nestedIssueTag']) Object.defineProperty(accessors, key,
    {get() {reads++; throw new Error('private');}});
  assert.equal(project(accessors), undefined);
  const proxy = new Proxy({}, {get() {reads++; throw new Error('private');},
    getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.equal(project(proxy), undefined);
  assert.equal(project({code: 'not a typed code', primaryCode: 'x'.repeat(129),
    issueTag: -1, nestedIssueTag: 65536}), undefined);
  assert.equal(reads, 0);
});

test('packed INFER dispatch evidence retains only existing bounded relative code sites', () => {
  const message = 'adapters/host-common/runtime-result.mjs:8:25\n' +
    'adapters/host-common/runtime-core.mjs:2448:29';
  const primary = {phase: 'dispatch', kind: 'code_site', message};
  let reads = 0;
  Object.defineProperty(primary, 'error', {get() {reads++; throw Error('opaque');}});
  const result = inferDispatchFailureData({code: 'MoonBitHostFailure', primaryDiagnostic: primary});
  assert.deepEqual(result, {code: 'MoonBitHostFailure',
    primaryDiagnostic: {phase: 'dispatch', kind: 'code_site', message}});
  assert(Object.isFrozen(result.primaryDiagnostic));
  assert.notEqual(result.primaryDiagnostic, primary);
  for (const invalid of ['/private/state/secret:1:1', 'adapters/../secret.mjs:1:1',
    'Error: private message', 'adapters/module.mjs:1:1\n'.repeat(9), 'x'.repeat(2049)]) {
    assert.deepEqual(inferDispatchFailureData({code: 'MoonBitHostFailure',
      primaryDiagnostic: {...primary, message: invalid}}), {code: 'MoonBitHostFailure'});
  }
  const accessor = {phase: 'dispatch', kind: 'code_site'};
  Object.defineProperty(accessor, 'message', {get() {reads++; throw Error('opaque');}});
  assert.deepEqual(inferDispatchFailureData({code: 'MoonBitHostFailure',
    primaryDiagnostic: accessor}), {code: 'MoonBitHostFailure'});
  assert.equal(reads, 0);
});

test('packed INFER dispatch evidence preserves an existing original component issue as scalar DATA', () => {
  const primary = {code: 'MoonBitHostFailure', phase: 'original_infer_component',
    kind: 'call_scope.foreign_owner', task: 0, unit: 1, step: 2, secret: 'not copied'};
  const result = inferDispatchFailureData({primaryDiagnostic: primary});
  assert.deepEqual(result, {primaryDiagnostic: {code: 'MoonBitHostFailure',
    phase: 'original_infer_component', kind: 'call_scope.foreign_owner', task: 0, unit: 1, step: 2}});
  assert(Object.isFrozen(result.primaryDiagnostic));
  for (const change of [{phase: 'future_owner'}, {kind: 'unrelated_issue'},
    {task: -1}, {unit: 2147483648}, {step: undefined}]) {
    assert.equal(inferDispatchFailureData({primaryDiagnostic: {...primary, ...change}}), undefined);
  }
});

test('packed INFER terminal failure context excludes Run references rows and opaque values', () => {
  const project = inferTerminalFailureData;
  let reads = 0;
  const terminal = {status: 'failed', next_action: {kind: 'none'},
    terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN'}, run_id: 'never disclose',
    ref: {private: true}, rows: ['never disclose']};
  for (const key of ['message', 'stack', 'cause']) Object.defineProperty(terminal, key,
    {get() {reads++; throw new Error('private');}});
  assert.deepEqual(project(terminal), {status: 'failed', nextAction: 'none',
    terminalCode: 'ACTQL_E_UNPUBLISHED_RUN'});
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.deepEqual(project(proxy), {});
  assert.deepEqual(project({status: 'failed', next_action: proxy, terminal_error: proxy}),
    {status: 'failed'});
  const accessors = {};
  for (const key of ['status', 'next_action', 'terminal_error']) Object.defineProperty(accessors, key,
    {get() {reads++; throw new Error('private');}});
  assert.deepEqual(project(accessors), {});
  assert.equal(reads, 0);
});

test('Effect fixture diagnostics preserve original throws and avoid opaque values', () => {
  let reads = 0;
  const original = Object.assign(new Error('private'), {code: 'MoonBitHostFailure', cause: {$tag: 7}});
  for (const name of ['message', 'stack']) Object.defineProperty(original, name,
    {get() {reads++; throw new Error('private');}});
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  for (const cause of [original, undefined, proxy]) {
    for (const diagnosticThrows of [false, true]) {
      let calls = 0;
      const diagnostics: SerializedEvent[] = [];
      const prepare = withEffectFixturePreparationDiagnostic(() => {calls++; throw cause;}, value => {
        diagnostics.push(JSON.parse(value));
        if (diagnosticThrows) throw new Error('authored diagnostic failure');
      });
      let rejected = false;
      try {prepare({prepared: {}, identity: {}});} catch (observed) {
        rejected = true;
        assert.equal(observed, cause);
      }
      assert(rejected);
      assert.equal(calls, 1);
      assert.deepEqual(diagnostics, [{phase: 'effect_definition_preparation',
        ...(cause === original ? {code: 'MoonBitHostFailure', issueTag: 7} : {}),
        limitsObserved: false}]);
    }
  }
  assert.equal(reads, 0);
});

test('packed INFER keeps at most its first original admission event in existing stderr evidence', () => {
  const lines: string[] = [], detail = Object.freeze({boundary:'model_provider'});
  const observe = createInferFailureObserver({emit:value=>lines.push(JSON.stringify(value)),readCalls:()=>0});
  observe('other_event',detail);
  observe('infer_preparation_rejected',detail);
  observe('infer_preparation_rejected',detail);
  observe('dispatch_failed',{code:'MoonBitHostFailure',issueTag:7});
  observe('dispatch_failed',{code:'second',issueTag:8});
  assert.deepEqual(lines.map(line=>JSON.parse(line)),[
    {event:'infer_preparation_rejected',boundary:'model_provider'},
    {event:'dispatch_failed',code:'MoonBitHostFailure',issueTag:7,calls:0},
  ]);
});

test('pending packed composition reports its original Run status before preserving the actual wait failure', async () => {
  for (const status of ['running','failed','needs_reconciliation']) {
    for (const primary of [new Error('original wait failure'),undefined]) {
      for (const diagnosticThrows of [false,true]) {
        const lines: {boundary: string; status?: string; expectedStatus: string}[] = [];let reads=0,rejected=false;
        try {
          await waitForPackedCompositionCheckpoint({async status(){reads++;return {status,privateInput:'never disclose'};}},
            async check=>{assert.equal(await check(),false);throw primary;},value=>{
              lines.push(value);if(diagnosticThrows)throw new Error('diagnostic failure');
            });
        } catch(error){rejected=true;assert.strictEqual(error,primary);}
        assert.equal(rejected,true);assert.equal(reads,1);
        assert.deepEqual(lines,[{boundary:'pending-composition-wait',status,expectedStatus:'waiting_checkpoint'}]);
        assert.equal(JSON.stringify(lines).includes('never disclose'),false);
      }
    }
  }
  await waitForPackedCompositionCheckpoint({async status(){return {status:'waiting_checkpoint'};}},
    async check=>assert.equal(await check(),true),()=>assert.fail('successful waiting must not report failure'));
});

test('packed composition retains the first original Model admission event in command stderr', () => {
  const lines: string[]=[];
  const observe=createInferFailureObserver({emit:value=>lines.push(JSON.stringify(value))});
  observe('unrelated',{});
  observe('infer_preparation_rejected',{boundary:'private-input'});
  observe('infer_preparation_rejected',{boundary:'model_execution',code:'MoonBitHostFailure',
    typedCause:'missing_body',cause:{$tag:3},ref:'private',input:['private']});
  observe('infer_preparation_rejected',{boundary:'model_dependencies',code:'later'});
  assert.deepEqual(lines.map(line=>JSON.parse(line)),[{event:'infer_preparation_rejected',
    boundary:'model_execution',code:'MoonBitHostFailure',typedCause:'missing_body',issueTag:3}]);
});

test('both packed Model consumers copy their shared diagnostic without a checkout fallback', async () => {
  const name = 'packed-infer-preparation-diagnostic.mjs';
  for (const file of ['test-packed-single-infer.mjs', 'test-packed-salesforce-source.mjs']) {
    const source = readFileSync(new URL(file, import.meta.url), 'utf8');
    let loop: ForOfStatement | undefined, writer: AwaitExpression | undefined;
    const visit = (node: AnyNode) => {
      if (!node || typeof node !== 'object') return;
      if (node.type === 'ForOfStatement' && node.right.type === 'ArrayExpression' &&
          node.right.elements.some(value => (value as Literal | undefined)?.value === name)) loop = node;
      for (const value of Object.values(node)) if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    };
    visit(parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}));
    assert(loop, file);
    const findWriter = (node: AnyNode) => {
      if (!node || typeof node !== 'object') return;
      if (node.type === 'AwaitExpression' && node.argument.type === 'CallExpression' &&
          (node.argument.callee as Identifier).name === 'writeFile') writer = node;
      for (const value of Object.values(node)) if (Array.isArray(value)) value.forEach(findWriter);
      else if (value && typeof value === 'object') findWriter(value);
    };
    findWriter(loop.body); assert(writer, file);
    const scratch = mkdtempSync(join(tmpdir(), 'actql-packed-diagnostic-'));
    try {
      const copy = new Function('root', 'repository', 'join', 'writeFile', 'readFile', 'name',
        'return (async()=>{' + source.slice(writer.start, writer.end) + ';})();');
      await copy(scratch, root, join, writeFile, readFile, name);
      assert.equal(readFileSync(join(scratch, name), 'utf8'),
        readFileSync(new URL('./fixtures/' + name, import.meta.url), 'utf8'));
      const copied = await import(pathToFileURL(join(scratch, name)).href);
      assert.deepEqual(copied.inferPreparationFailureData({boundary: 'model_provider', code: 'Original'}),
        {boundary: 'model_provider', code: 'Original'});
    } finally {rmSync(scratch, {recursive: true, force: true});}
  }
});

test('packed INFER metadata uses the same installed Local policy without reidentifying its Model', async () => {
  const script=readFileSync(new URL('./test-packed-single-infer.mjs',import.meta.url),'utf8');
  const tree=parseJavaScript(script,{ecmaVersion:'latest',sourceType:'module'});
  let writer: CallExpression | undefined;
  const declarations = new Map<string, VariableDeclaration>();
  (function visit(node: AnyNode){if(!node||typeof node!=='object')return;
    if(node.type==='VariableDeclaration'&&node.declarations.length===1&&
        ['baseEnvironment','hostCapacityPolicy'].includes((node.declarations[0].id as Identifier)?.name)){
      const name=(node.declarations[0].id as Identifier).name;
      assert.equal(declarations.has(name),false);declarations.set(name,node);
    }
    if(node.type==='CallExpression'&&(node.callee as Identifier).name==='writeFile'&&
        node.arguments[0]?.type==='CallExpression'&&(node.arguments[0].callee as Identifier).name==='join'&&
        node.arguments[0].arguments.some(arg=>arg.type==='Literal'&&arg.value==='base-environment.json')){
      assert.equal(writer,undefined);writer=node;
    }
    for(const value of Object.values(node))if(Array.isArray(value))value.forEach(visit);
    else if(value&&typeof value==='object')visit(value);
  })(tree);assert(writer);
  const wire=readFileSync(new URL('../spec/local-check-environment.json',import.meta.url),'utf8');
  const originalPolicy=Object.freeze({}), moon: FixturePolicyRuntime={
    clientLocalResourcePolicyOriginal(){return originalPolicy;},
    clientLocalResourcePolicyRowCeiling(value: object){assert.equal(value,originalPolicy);return 203;},
    clientLocalResourcePolicyModelRequestByteCeiling(value: object){assert.equal(value,originalPolicy);return 65536n;},
    clientProgramCheckEnvironment(value: string, cid: string){assert.equal(JSON.parse(value).evidence_bundle_cid,cid);return {};},
  };
  const actualHost=selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime,wire.trimEnd(),
    JSON.parse(wire).host_policy_profile.capacity);
  assert.notEqual(JSON.parse(actualHost).host_policy_profile.capacity.max_model_request_bytes_per_item,
    JSON.parse(selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime,wire.trimEnd()))
      .host_policy_profile.capacity.max_model_request_bytes_per_item);
  const AsyncFunction=Object.getPrototypeOf(async function(){}).constructor;
  const bindings=['baseEnvironment','hostCapacityPolicy'].map(name=>{
    const declaration=declarations.get(name);assert(declaration&&declaration.end<writer!.start);
    return script.slice(declaration.start,declaration.end);
  }).join('\n');
  const produce=new AsyncFunction('root','repository','readFile','join','installedRuntime',
    'selectInstalledLocalMaterializationEnvironment',bindings+'\nreturn ('+
    script.slice(writer.arguments[1].start,writer.arguments[1].end)+');');
  const prepared=await produce('/app','/repo',async(path: string, encoding: BufferEncoding)=>{
    assert.equal(path,join('/repo','spec/local-check-environment.json'));
    return encoding==='utf8'?wire:Buffer.from(wire);
  },join,moon,selectInstalledLocalMaterializationEnvironment);
  const configured=inferConfiguration(JSON.parse(prepared));
  const composed=composeInstalledCheckEnvironment(moon,actualHost,actualHost,
    configured.installation.environmentWire);
  assert.deepEqual(JSON.parse(composed).host_policy_profile,JSON.parse(actualHost).host_policy_profile);
  const raw=inferConfiguration(JSON.parse(wire));
  assert.equal(configured.taskCid,raw.taskCid);
  assert.deepEqual(configured.installation.executionContracts,raw.installation.executionContracts);
  assert.deepEqual(configured.installation.dependencyBodies,raw.installation.dependencyBodies);
  assert.deepEqual(JSON.parse(configured.installation.environmentWire).model_task_contracts,
    JSON.parse(raw.installation.environmentWire).model_task_contracts);
  const {evidence_bundle_cid: ignored,...changed}=JSON.parse(configured.installation.environmentWire);
  void ignored;
  (changed.host_policy_profile as {capacity: Record<string, number>}).capacity.max_effect_items++;
  assert.throws(()=>composeInstalledCheckEnvironment(moon,actualHost,actualHost,
    inferCanonical({...changed,evidence_bundle_cid:inferCid(changed)})), error=>{
    assert.equal((error as HookFault).code,'InstalledCheckEnvironmentConflict');assert.equal((error as HookFault).cause,'EnvironmentBase');return true;
  });
  const originalFailure=new Error('OriginalLocalPolicyUnavailable');
  await assert.rejects(produce('/app','/repo',async()=>wire,join,
    {...moon,clientLocalResourcePolicyRowCeiling(){throw originalFailure;}},
    selectInstalledLocalMaterializationEnvironment), error=>error===originalFailure);
});

test('packed composition Source publications retain the authored Host policy before installation', async () => {
  const baseWire = readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8').trimEnd();
  const base = JSON.parse(baseWire);
  // Explicit admission port: this checks the actual JS policy-composition
  // boundary and fixture identities, not native semantic or physical backing.
  const moon = {clientProgramCheckEnvironment(wire: string, evidenceCid: string) {
    const {evidence_bundle_cid: actual, ...body} = JSON.parse(wire);
    assert.equal(actual, evidenceCid);
    assert.equal(actual, contentCid(body));
    return {};
  }};
  for (const name of ['left', 'right']) {
    const original = JSON.parse(readFileSync(new URL(
      `../adapters/host-node/fixtures/two-source/${name}.environment.json`, import.meta.url), 'utf8'));
    const before = structuredClone(original);
    const unbound = await publicFixtureEnvironment(original);
    assert.deepEqual(unbound.host_policy_profile, original.host_policy_profile,
      'omitting a Host policy retains the authored older fixture, not current policy');
    assert.notDeepEqual(unbound.host_policy_profile, base.host_policy_profile);
    assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, canonicalText(unbound)),
      error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
    const {evidence_bundle_cid: ignored, ...differentHost} = structuredClone(base);
    void ignored;
    differentHost.host_policy_profile.capacity.max_relation_output_rows++;
    const differentHostWire = canonicalText({...differentHost,
      evidence_bundle_cid: contentCid(differentHost)});
    assert.throws(() => composeInstalledCheckEnvironment(moon, differentHostWire, canonicalText(unbound)),
      error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
    const selected = await publicFixtureEnvironment(original, base.host_policy_profile);
    assert.deepEqual(selected.host_policy_profile, base.host_policy_profile);
    assert.notStrictEqual(selected.host_policy_profile, base.host_policy_profile);
    for (const key of Object.keys(unbound).filter(key =>
      !['host_policy_profile', 'evidence_bundle_cid'].includes(key))) {
      assert.deepEqual(selected[key as keyof typeof selected], unbound[key as keyof typeof unbound], key);
    }
    assert.deepEqual(original, before);
    const composed = composeInstalledCheckEnvironment(moon, baseWire, canonicalText(selected));
    assert.deepEqual(JSON.parse(composed).host_policy_profile, base.host_policy_profile);
    const changed = structuredClone(selected);
    (changed.host_policy_profile as {capacity: Record<string, number>}).capacity.max_effect_items++;
    delete changed.evidence_bundle_cid;
    changed.evidence_bundle_cid = contentCid(changed);
    assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, canonicalText(changed)),
      error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
  }
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(script, {ecmaVersion: 'latest', sourceType: 'module'});
  const calls: CallExpression[] = [];
  (function visit(node: AnyNode) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'CallExpression' && (node.callee as Identifier).name === 'publicFixtureEnvironment') calls.push(node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    }
  })(tree);
  assert.equal(calls.length, 2);
  for (const call of calls) {
    assert.equal(script.slice(call.arguments[1].start, call.arguments[1].end),
      'hostBaseEnvironment.host_policy_profile');
  }
});

test('public check Source fixture preserves original declarations under its supplied Host policy', () => {
  const source = JSON.parse(readFileSync(new URL('../adapters/host-node/fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  const before = structuredClone(source);
  const selected = readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8').trimEnd();
  const document = clientCheckSourceEnvironment(source, selected);
  const moon = {clientProgramCheckEnvironment(wire: string, cid: string) {
    const {evidence_bundle_cid: actual, ...body} = JSON.parse(wire);
    assert.equal(actual, cid);assert.equal(actual, contentCid(body));return {};
  }};
  const composed = composeInstalledCheckEnvironment(moon, selected, canonicalText(document));
  assert.deepEqual(JSON.parse(composed).host_policy_profile, JSON.parse(selected).host_policy_profile);
  for (const name of Object.keys(before).filter(name => !['host_policy_profile', 'evidence_bundle_cid'].includes(name))) {
    assert.strictEqual(document[name], source[name]);assert.deepEqual(document[name], before[name]);
  }
  assert.deepEqual(source, before);
});

test('public check Source fixture retains independently supplied Remote Effect policy and rejects conflicts', () => {
  const source = JSON.parse(readFileSync(new URL('../adapters/host-node/fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  const original = structuredClone(source);
  const body = JSON.parse(readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8'));
  delete body.evidence_bundle_cid;
  body.host_policy_profile.capacity.max_relation_output_rows += 1;
  const selected = canonicalText({...body, evidence_bundle_cid:contentCid(body)});
  const document = clientCheckSourceEnvironment(source, selected);
  const moon = {clientProgramCheckEnvironment(wire: string, cid: string) {
    assert.equal(JSON.parse(wire).evidence_bundle_cid, cid);return {};
  }};
  const composed = composeInstalledCheckEnvironment(moon, selected, canonicalText(document));
  assert.deepEqual(JSON.parse(composed).host_policy_profile, body.host_policy_profile);
  const changed = structuredClone(document);
  (changed.host_policy_profile as {capacity: Record<string, number>}).capacity.max_effect_items += 1;
  delete changed.evidence_bundle_cid;
  const foreign = canonicalText({...changed, evidence_bundle_cid:contentCid(changed)});
  assert.throws(() => composeInstalledCheckEnvironment(moon, selected, foreign),
    error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
  assert.deepEqual(source, original);
  for (const key of Object.keys(original).filter(key => !['host_policy_profile', 'evidence_bundle_cid'].includes(key))) {
    assert.strictEqual(document[key], source[key]);
  }
});

// Evaluate the existing CLI selection prelude, including its admission flags.
// The expected cases below remain independently authored, never read from output.
function fixtureSelection(script: string, flags: ScriptSelection, expression: string) {
  const start = script.indexOf('const admissionHttpsOnly = process.argv');
  const end = script.indexOf('const inferEnabled =');
  assert.ok(start >= 0 && end > start, 'complete registered CLI selection prelude');
  return JSON.parse(runInNewContext(script.slice(start, end) +
    '\nJSON.stringify(' + expression + ')',
  {process: {argv: ['node', 'harness', ...flags]}, optionalEffectCases}));
}

test('the submitted JSON fixture binds only the newly published MappingRef', () => {
  const original = structuredClone(compositionTemplate);
  const first = compositionProgram('fixture-mapping-first');
  const second = compositionProgram('fixture-mapping-second');
  const update = (program: ReturnType<typeof compositionProgram>) => (program.stages.find(stage => stage.id === 'apply')!.effects as {save: {update: {mapping: string}}}).save.update;
  assert.equal(update(first).mapping, 'fixture-mapping-first');
  assert.equal(update(second).mapping, 'fixture-mapping-second');
  update(first).mapping = update(second).mapping = '__PUBLICATION_MAPPING_REF__';
  assert.deepEqual(first, original);
  assert.deepEqual(second, original);
  assert.deepEqual(compositionTemplate, original);
  assert.throws(() => compositionProgram(''));
});

test('the authored text fixture binds only its published MappingRef', () => {
  for (const mapping of ['fixture-mapping-first', 'fixture-mapping-second']) {
    const text = compositionText(mapping);
    assert.equal(text.replace(mapping, '__PUBLICATION_MAPPING_REF__'), compositionTextTemplate);
    assert(text.includes('MAX_OUTPUT_ROWS 10'));
    assert(text.includes('|> ASSERT UNIQUE BY (id)'));
    assert(text.includes('|> EFFECT save UPDATE'));
    assert.equal(text.match(/WHERE id = id/gu)!.length, 2);
  }
  for (const mapping of ['', 'bad`reference', 'bad\nreference']) {
    assert.throws(() => compositionText(mapping));
  }
});

test('ordinary packed composition ships JSON and authored text with independent replay expectations', () => {
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const selection = (flags: ScriptSelection) => fixtureSelection(script, flags, 'compositionCases');
  assert.deepEqual(selection([]), ['source', 'infer', 'infer-model-approval', 'infer-text', 'infer-graph-node', 'infer-graph-edge', 'read-approval']);
  assert.deepEqual(selection(['--two-source-effect']), ['two-source']);
  assert.deepEqual(selection(['--composed-infer']), ['infer', 'infer-text']);
  assert.deepEqual(selection(['--model-approval-only']), ['infer-model-approval']);
  assert.deepEqual(selection(['--composed-text']), ['infer-text']);
  assert.deepEqual(selection(['--composed-graph-node']), ['infer-graph-node']);
  assert.deepEqual(selection(['--composed-graph-edge']), ['infer-graph-edge']);
  assert.deepEqual(selection(['--composed-graph']), ['infer-graph-node', 'infer-graph-edge']);
  assert.deepEqual(selection(['--two-source-read-approval']), ['read-approval']);
  assert.deepEqual(selection(['--optional-effect-only']), []);

  for (const name of ['composed-infer-effect.program.template.json',
    'composed-infer-effect.expected.json', 'composed-infer-effect.aql.template']) {
    assert(script.includes("'" + name + "'"), 'isolated consumer must receive ' + name);
  }
  assert.deepEqual((compositionExpectations as CompositionExpectation).sourceReadSessions, [2, 0, 0, 0]);
  assert.deepEqual(compositionExpectations.modelInputs, [100, 200]);
  // INFER outcome=ok refines the value to the original non-null success
  // contract (language.md INFER), including its required risk field.
  const classify = compositionTemplate.stages.find(stage => stage.id === 'classify');
  assert.ok(classify!.steps.some(step => JSON.stringify((step as {filter?: unknown}).filter) ===
    JSON.stringify({eq: [{field: 'outcome'}, {literal: 'ok'}]})));
  for (const fields of [compositionExpectations.classifiedColumns, compositionExpectations.updateColumns]) {
    assert.deepEqual(fields.find(field => field.name === 'risk')!.contract,
      {type: 'string', nullable: false});
  }
  assert.deepEqual((compositionExpectations as CompositionExpectation).effectWriteCounts, [0, 0, 1, 1]);
  assert.deepEqual((compositionExpectations as CompositionExpectation).restartBoundaries,
    ['capture-waiting', 'approval-committed']);
});

test('Source approval narrowing preserves ordinary optional Effect pairs and restart outputs', () => {
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const selection = (flags: ScriptSelection) => fixtureSelection(script, flags, 'optionalCases');
  assert.deepEqual(selection([]), ['native-json', 'broad-text']);
  assert.deepEqual(selection(['--optional-effect-only']), ['native-json', 'broad-text']);
  for (const flag of ['--two-source-read-approval', '--two-source-effect',
    '--composed-infer', '--composed-text']) assert.deepEqual(selection([flag]), []);
  const output = script.match(/process\.stdout\.write\((boundary[^,]+),/u)?.[1];
  assert.ok(output, 'the same termination driver must serve both approval paths and the pure pair');
  for (const [boundary, expected] of [
    ['source-waiting', 'held\\n'], ['capture-waiting', 'held\\n'], ['completed', 'held\\n'],
    ['source-approval-committed', 'approved\\n'], ['approval-committed', 'approved\\n'],
  ]) assert.equal(runInNewContext(output, {boundary}), expected);
  assert.ok(script.includes("name === 'effect_resume_failed' || name === 'source_resume_failed'"));
  assert.ok(script.includes("optionalKind && name === 'acquisition_completed'"));
});

test('packed Source approval keeps independent read and Effect restart counters', () => {
  const expected = JSON.parse(readFileSync(new URL(
    './fixtures/two-source-read-approval.expected.json', import.meta.url), 'utf8'));
  assert.deepEqual(expected.sourceProviderOpenCounts,
    [[1, 0], [1, 0], [1, 1], [1, 1], [1, 1], [1, 1]]);
  assert.deepEqual(expected.sourceReadSessions, [1, 0, 1, 0, 0, 0]);
  assert.deepEqual(expected.effectWriteCounts, [0, 0, 0, 0, 1, 1]);
  assert.deepEqual(expected.restartBoundaries, ['source-waiting',
    'source-approval-committed', 'capture-waiting', 'approval-committed']);
});

test('packed Source approval preserves the credential Site account identity', () => {
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const accountConfiguration = JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'shared-site-account',
    entries: [{entry_id: 'a-fixture-model', outcome: 'allow',
      principal: {all: true}, connection: {any_of: ['unused-model']},
      resource: {any_of: ['unused-task']}, operation: {any_of: ['infer']}, exclusions: []}],
  });
  const setup = script.slice(script.indexOf('const authorization = JSON.parse(readFileSync'),
    script.indexOf('const pendingScratch ='));
  const actual = JSON.parse(runInNewContext(setup + '\nJSON.stringify(authorization)', {
    readFileSync: () => JSON.stringify({accountConfiguration}),
    sourceReadApproval: true, modelApproval: false,
    process: {env: {}, argv: ['node', 'packed-fixture']},
  }));
  assert.equal(actual.accountConfiguration, accountConfiguration,
    'an unused Model rule must not make Host and Site configuration CIDs diverge');
  assert(script.includes('if (!sourceReadApproval) {\n    const model = await modelConfiguration'),
    'Source approval case still installs no Model');
});

test('packed Effect target reads keep distinct approval phases and independent provider counts', () => {
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const select = (flags: ScriptSelection) => fixtureSelection(script, flags,
    '{targetReadApprovalEnabled, compositionCases, optionalCases}');
  assert.equal(select([]).targetReadApprovalEnabled, true);
  assert.deepEqual(select(['--target-read-approval']), {
    targetReadApprovalEnabled: true, compositionCases: [], optionalCases: []});
  assert.equal(select(['--two-source-read-approval']).targetReadApprovalEnabled, false);
  assert.deepEqual(select([]).compositionCases,
    ['source', 'infer', 'infer-model-approval', 'infer-text', 'infer-graph-node', 'infer-graph-edge', 'read-approval']);
  assert.deepEqual(select([]).optionalCases, ['native-json', 'broad-text']);
  const expected = JSON.parse(readFileSync(new URL(
    './fixtures/effect-target-read-approval.expected.json', import.meta.url), 'utf8'));
  assert.deepEqual(expected.targetReadCounts, [0, 0, 0, 0, 8, 8, 12, 12]);
  assert.deepEqual(expected.effectWriteCounts, [0, 0, 0, 0, 0, 0, 4, 4]);
  assert.equal(expected.writes.length, 4);
  assert.ok(script.includes("['target-answer', ['0'], 'approved']"));
  assert.ok(script.includes("['target-answer', ['1'], 'approved']"));
  assert.ok(script.includes("delete environment.ACTQL_LOCAL_SOURCE_PROFILE"));
  assert.ok(script.includes("'effect-target-read-approval.expected.json'"));
});

test('Client preparation exposes runtime adapters and wire freshness as separate timed steps', () => {
  const original = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
    .scripts['check:distribution-client'].split(' && ').slice(0, 4);
  const ids = ['distribution-runtime', 'distribution-adapters',
    'distribution-publication-wire-check', 'distribution-preparation'];
  for (const name of ['client-distribution', 'client-distribution-callers', 'client-distribution-mutations']) {
    const steps = ids.map(id => jobs[name].steps.find(step => step.id === id));
    assert(steps.every(Boolean), name);
    assert.deepEqual(steps.map(step => step!.run!), original);
    for (const step of steps) {
      assert.deepEqual(step!.env!, {TMPDIR: '${{ github.workspace }}/_build'});
      assert.equal(step!.if!, undefined, 'default success prevents a later preparation stage from bypassing failure');
      assert.equal(step!['continue-on-error'], undefined);
    }
    const positions = steps.map(step => jobs[name].steps.indexOf(step!));
    assert(positions.every((value, index) => index === 0 || value > positions[index - 1]),
      'Preparation commands retain dependency order without requiring adjacent display steps');
  }
});

test('normal distribution executes all original Explanation consumers once after preparation', t => {
  const files = ['client-run-explanation-https.test.mjs', 'client-run-explanation-sdk.test.mjs',
    'client-original-explanation-journal.test.mjs', 'client-run-explanation.test.mjs']
    .map(file => `adapters/host-node/${file}`);
  const recipe = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
    .scripts['check:distribution-client'].split(' && ');
  const job = jobs['client-distribution'];
  let consumer;
  for (const file of files) {
    readFileSync(new URL('../' + file, import.meta.url));
    assert.equal(recipe.filter((command: string) => command.split(/\s+/u).includes(file)).length, 1, file);
    const owners = Object.entries(jobs).flatMap(([name, value]) => (value.steps ?? [])
      .filter(step => step.run?.split(/\s+/u).includes(file)).map(step => ({name, step})));
    assert.equal(owners.length, 1, file);
    assert.equal(owners[0].name, 'client-distribution');
    consumer ??= owners[0].step;
    assert.equal(owners[0].step, consumer);
    assert.equal(consumer!.run!.split(/\s+/u).filter(value => value === file).length, 1, file);
  }
  const prerequisite = job.steps.find(step => step.id === 'distribution-preparation');
  assert(prerequisite && job.steps.indexOf(prerequisite) < job.steps.indexOf(consumer!));
  assert.equal(consumer!.if!, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(consumer!['continue-on-error'], undefined);
  assert.deepEqual(consumer!.env!, prerequisite.env);
  const directory = mkdtempSync(join(tmpdir(), 'actql-explanation-ci-command-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  writeFileSync(join(directory, 'node'),
    '#!/bin/sh\nprintf "%s\\n" "$@" > "$ACTQL_EXPLANATION_ARGS"\nexit "$ACTQL_EXPLANATION_STATUS"\n', {mode: 0o755});
  const argumentsFile = join(directory, 'args.txt');
  for (const status of [0, 73]) {
    const actual: import('node:child_process').SpawnSyncReturns<string> = spawnSync('/bin/sh', ['-c', consumer!.run!], {cwd: root, encoding: 'utf8', timeout: 3000,
      env: {...process.env, PATH: directory, ACTQL_EXPLANATION_ARGS: argumentsFile,
        ACTQL_EXPLANATION_STATUS: String(status)}});
    assert.equal(actual.error, undefined); assert.equal(actual.signal, null);
    assert.equal(actual.status, status, actual.stderr);
    const args = readFileSync(argumentsFile, 'utf8').trim().split('\n');
    assert(args.includes('--test'));
    assert(!args.some(arg => /^--test-(?:name|skip)-pattern/u.test(arg)));
    for (const file of files) assert.equal(args.filter(arg => arg === file).length, 1, file);
  }
});

for (const file of ['packages/explorer/test/static-explanation.actual.test.mjs',
  'packages/explorer-ui/test/read-model.actual.test.mjs']) {
  test(`Explorer Common presentation runs once after client runtime preparation: ${file}`, () => {
    const original = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
      .scripts['check:distribution-client'].split(' && ');
    const callers = jobs['client-distribution-callers'].steps;
    const prepare = callers.find(step => step.id === 'distribution-preparation');
    const consumers = Object.entries(jobs).flatMap(([name, job]) => (job.steps ?? [])
      .filter(step => step.run?.split(/\s+/u).includes(file)).map(step => ({name, step})));
    assert.deepEqual(consumers.map(consumer => consumer.name), ['client-distribution-callers']);
    const [{step}] = consumers;
    assert.equal(step!.run!.split(/\s+/u).filter(argument => argument === file).length, 1);
    assert(prepare && callers.indexOf(prepare) < callers.indexOf(step!));
    assert.equal(step!.if!, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
    assert.equal(step['continue-on-error'], undefined);
    assert.deepEqual(step!.env!, prepare.env);
    const local = original.flatMap((command: string, index: number) =>
      command.split(/\s+/u).filter(argument => argument === file).map(() => index));
    assert.equal(local.length, 1);
    const prepareIndex = original.indexOf(prepare.run);
    assert(prepareIndex >= 0 && local[0] > prepareIndex);
    const runner = ['node', 'scripts/local-checks.mjs', 'test', 'node', '--'];
    assert.deepEqual(original[local[0]].split(/\s+/u).slice(0, runner.length), runner);
    assert.deepEqual(step!.run!.split(/\s+/u).slice(0, runner.length), runner);
  });
}

test('source-response custody has one same-environment normal Client owner', () => {
  const file = 'adapters/host-common/source-response-custody.test.mjs';
  assert(!runs('client-distribution').some(command => command.split(/\s+/u).includes(file)));
  const owner = jobs['client-distribution-callers'].steps.filter(step => step.run?.split(/\s+/u).includes(file));
  assert.equal(owner.length, 1);
  assert.equal(owner[0].run, `node scripts/local-checks.mjs test node -- ${file}`);
  assert.equal(owner[0].if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.deepEqual(owner[0].env, {TMPDIR: '${{ github.workspace }}/_build'});
  const local = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
    .scripts['check:distribution-client'].split(' && ');
  assert.equal(local.filter((command: string) => command.split(/\s+/u).includes(file)).length, 1);
  assert(local.includes(owner[0].run));
});

const preparesRuntime = ({run = '', uses = ''}: WorkflowStep) =>
  /(?:^|\n)\s*(?:node scripts\/(?:build-runtime-packages|build-local-node-adapters)\.mjs(?:\s|$)|npm run build(?:\s|$)|moon build(?:\s|$))/u.test(run) ||
  /(?:^|\/)download-client-packages(?:$|@)/u.test(uses);

function assertLintProfiles(step: WorkflowStep, enabledProfiles: readonly string[]) {
  const condition = (step!.if! ?? 'true').replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  // These ordinary steps must keep Actions' implicit success() prerequisite;
  // a status override or continue-on-error could hide an earlier failure.
  assert(!/\b(?:always|failure|cancelled)\s*\(/u.test(condition));
  assert.notEqual(step['continue-on-error'], true);
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation']) {
    const enabled = runInNewContext(condition, {
      needs: {'select-targets': {outputs: {profile}}},
      startsWith: (value: string, prefix: string) => value.startsWith(prefix),
    }, {timeout: 100});
    assert.equal(enabled, enabledProfiles.includes(profile), profile);
  }
}

test('source-only Client wire and scratch tests do not wait for a producer or runtime', () => {
  const files = ['packages/client-wire/cancel-identity.test.mjs',
    'packages/client-wire/submission-check-semantics.test.mjs', 'scripts/owned-scratch.test.mjs'];
  const step = jobs.lint.steps.find(step => step.name === 'Test source-only Client wire contracts');
  assert(step);
  assert.deepEqual(jobs.lint.needs, ['select-targets']);
  assertLintProfiles(step!, ['full']);
  assert.equal(step!.run!, 'node scripts/local-checks.mjs test node --timeout-seconds 120 --kill-grace-seconds 5 -- ' + files.slice(0, 2).join(' '));
  assert(!jobs.lint.needs!.includes('client-packages'));
  assert(!jobs.lint.steps.slice(0, jobs.lint.steps.indexOf(step!)).some(preparesRuntime));
  const scratch = jobs.lint.steps.find(step => step!.run! === 'node --test scripts/owned-scratch.test.mjs');
  assert(scratch);
  assertLintProfiles(scratch, ['full', 'maintenance', 'focused-tests']);
  const owners = ['lint', ...groups].flatMap(name => jobs[name].steps.filter(step => step!.run!)
    .map(step => ({name, command: step!.run!})));
  for (const file of files) {
    const selected = owners.filter(owner => owner.command.split(/\s+/u).includes(file));
    assert.equal(selected.length, 1, file);
    assert.equal(selected[0].name, 'lint', file);
  }
  const mutation = runs('client-distribution-mutations');
  for (const script of ['check-read-row-mutations', 'check-submission-input-mutations',
    'check-submission-check-observation-mutations', 'check-effect-uncertainty-mutations'])
    assert(mutation.includes(`node scripts/${script}.mjs`), 'mutation baseline and restoration stay in their original owner');
});

test('source-only evaluation tests have one early bounded CI owner', () => {
  const files = ['examples/infer-evaluation/evaluate.test.mjs',
    'examples/infer-evaluation/compare-source-instructions.test.mjs'];
  const step = jobs.lint.steps.find(step => step.name === 'Test source-only INFER evaluation contracts');
  assert(step);
  assert.deepEqual(jobs.lint.needs, ['select-targets']);
  assertLintProfiles(step!, ['full', 'maintenance', 'focused-tests']);
  assert.equal(step!.run!, 'node scripts/local-checks.mjs test node --timeout-seconds 120 --kill-grace-seconds 5 -- ' + files.join(' '));
  assert(!jobs.lint.steps.slice(0, jobs.lint.steps.indexOf(step!)).some(preparesRuntime));
  const owners = ['lint', ...groups].flatMap(name => jobs[name].steps.filter(step => step!.run!)
    .map(step => ({name, command: step!.run!})));
  const local = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts['check:distribution-client'];
  for (const file of files) {
    const selected = owners.filter(owner => owner.command.split(/\s+/u).includes(file));
    assert.deepEqual(selected.map(owner => owner.name), ['lint']);
    assert(local.split(/\s+/u).includes(file));
  }
});

test('three-Source packed approval publishes three distinct bound input names', async t => {
  const {mockProjectFiles: original} = await import('./fixtures/hubspot-approval/mock-project.mjs');
  const {mockProjectFiles: threeSource} = await import('./fixtures/hubspot-approval/three-source-mock-project.mjs');
  const selection = {recordId: '9007199254740993', previousName: 'Before', nextName: 'After'};
  const originalFiles = original(selection), selectedFiles = threeSource(selection);
  const originalCatalog = JSON.parse(originalFiles['mock/catalog.json']);
  const selectedCatalog = JSON.parse(selectedFiles['mock/catalog.json']);
  const aliases = selectedCatalog.connections.hubspot.query_aliases;
  assert.deepEqual(aliases, [
    {name: 'hubspot.companies', resource: 'companies'},
    {name: 'hubspot.companies_middle', resource: 'companies'},
    {name: 'hubspot.companies_right', resource: 'companies'},
  ]);
  const program = readFileSync(new URL('./fixtures/hubspot-approval/three-source-update.aql', import.meta.url), 'utf8');
  const relations = [...program.matchAll(/\b(?:FROM|JOIN)\s+(\S+)\s+AS\b/gu)].map(match => match[1]);
  assert.deepEqual(relations, aliases.map(alias => alias.name));
  assert.equal(new Set(relations).size, 3, 'SQL range aliases alone do not create separate published inputs');
  // Only published-name DATA differs; all schema, backing data, write and
  // approval policy, original identifiers and default fixture files remain.
  selectedCatalog.connections.hubspot.query_aliases = originalCatalog.connections.hubspot.query_aliases;
  assert.deepEqual(selectedCatalog, originalCatalog);
  selectedFiles['mock/catalog.json'] = originalFiles['mock/catalog.json'];
  assert.deepEqual(selectedFiles, originalFiles);
  assert(runs('client-packed').includes('node scripts/test-packed-hubspot-source.mjs --ci --mock-hubspot-three-source-approval'));
  const application = mkdtempSync(join(tmpdir(), 'actql-packed-three-source-'));
  t.after(() => rmSync(application, {recursive: true, force: true}));
  const packedSelection = {application, approvalConnector: 'hubspot', mockConnector: 'hubspot', mockVariant: 'three-source'};
  const staged = await stagePackedRecordApprovalFixtures({repository: root, ...packedSelection});
  const fixture = 'scripts/fixtures/hubspot-approval/';
  const substitutions = [
    {destination: fixture + 'mock-project.mjs', source: fixture + 'three-source-mock-project.mjs'},
    {destination: fixture + 'update.aql', source: fixture + 'three-source-update.aql'},
  ];
  assert.deepEqual((staged.inputs as (typeof staged.inputs[number] & {sourcePath?: string})[]).filter(input => input.sourcePath !== undefined)
    .map(({path, sourcePath}) => ({destination: path, source: sourcePath})), substitutions);
  for (const {destination, source} of substitutions) {
    const bytes = readFileSync(join(root, source));
    assert.deepEqual(readFileSync(join(application, destination)), bytes);
    assert.notDeepEqual(bytes, readFileSync(join(root, destination)));
  }
  const {files, options} = packedRecordApprovalInvocation({...packedSelection, env: {}});
  assert.deepEqual(files, ['scripts/fixtures/packed-record-approval-mock.mjs']);
  assert.equal(options.expectedTests, 1);
  assert.equal((options.env as NodeJS.ProcessEnv).ACTQL_RECORD_APPROVAL_MOCK_VARIANT, 'three-source');
  assert.equal((options.env as NodeJS.ProcessEnv).ACTQL_RECORD_APPROVAL_REMOVE_PROGRAMS, '1');
});

test('Client lanes cover local acceptance without positional command snapshots', () => {
  const original = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'))
    .scripts['check:distribution-client'].split(' && ');
  const partitions = Object.fromEntries(groups.filter(name =>
    name.startsWith('client-distribution')).map(name => [name, true]));
  const preparation = (command: string) => /^node scripts\/(?:build-runtime-packages|build-local-node-adapters|generate-client-publication-wire|generate-client-host-wire)\.mjs(?: |$)/u.test(command);
  const movedNative = new Set(['moon build --target native --release src/cmd/native_client',
    'node scripts/test-native-client.mjs']);
  // Node file ownership is independent of command grouping and file order.
  // Other actual entry points retain their complete invocation as the key.
  const obligations = (commands: readonly string[]) => commands.flatMap((command: string) => {
    const direct = /^node --test (.+)$/u.exec(command);
    const bounded = /^node scripts\/local-checks\.mjs test node(?: --(?:timeout-seconds|kill-grace-seconds) \d+)* -- (.+)$/u.exec(command);
    return direct || bounded ? (direct ?? bounded)![1].trim().split(/\s+/u).map(file => `test:${file}`)
      : [command.trim()];
  });
  const required = obligations(original.filter((command: string) => !preparation(command) && !movedNative.has(command)));
  const scheduled = obligations([...Object.keys(partitions).flatMap(runs), ...runs('lint'), ...runs('host')]);
  assert.equal(new Set(required).size, required.length, 'Local acceptance must not duplicate an obligation');
  const gaps = required.flatMap((key: string) => {
    const count = scheduled.filter(value => value === key).length;
    return count === 1 ? [] : [`${count} owners: ${key}`];
  });
  assert.deepEqual(gaps, [], 'Missing or duplicated local acceptance across Client, lint and Host');
  const contentFile = 'adapters/host-common/content-output-demand.test.mjs';
  const callerJob = jobs['client-distribution-callers'];
  const contentOwner = callerJob.steps.find(step => step.run?.split(/\s+/u).includes(contentFile));
  assert(contentOwner, 'Content demand keeps its prepared caller owner');
  assert.equal(contentOwner.if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(contentOwner['continue-on-error'], undefined);
  assert(callerJob.steps.findIndex(step => step.id === 'distribution-preparation') < callerJob.steps.indexOf(contentOwner));
  const hooks = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts;
  assert.equal(hooks['postcheck:distribution-client'], 'npm run check:provider-ai-sdk && npm run check:otel-node');
  assert.deepEqual(hooks['postcheck:distribution-client'].split(' && '),
    runs('client-distribution').slice(-2), 'local lifecycle and independent CI owners execute the same two commands once');
  assert.equal(hooks['check:otel-node'], 'npm ci --prefix packages/otel-node --ignore-scripts && node scripts/test-otel-node.mjs');
  assert(jobs.client.needs!.includes('native-cli-installed'));
  const installed = readFileSync(new URL('./ci-native-cli-installed.mjs', import.meta.url), 'utf8');
  assert(installed.includes("join(repository, 'scripts/test-native-client.mjs')"));
  assert(!jobs['client-distribution-packed'].steps.some(step => step.id === 'distribution-preparation'),
    'normal tar acceptance does not rebuild the checkout runtime');
  const approvalSteps = jobs['client-packed'].steps.filter(step =>
    step.run?.startsWith('node scripts/test-packed-hubspot-source.mjs --ci '));
  assert(approvalSteps.length > 0, 'Connector acquisition acceptance must be scheduled');
  const originalKintone = approvalSteps.find(step => step.name === 'Test packed kintone record approval and original Saved');
  assert(originalKintone, 'The original update uses the ordinary installed runner');
  const authoredSelections = new Map([
    ['packed-kintone-delete', {file: 'delete', kind: 'delete', absent: false}],
    ['packed-kintone-upsert-present', {file: 'upsert-present', kind: 'upsert', absent: false}],
    ['packed-kintone-upsert-absent', {file: 'upsert-absent', kind: 'upsert', absent: true}],
  ]);
  for (const id of authoredSelections.keys()) {
    assert.equal(approvalSteps.filter(step => step.id === id).length, 1, id);
  }
  for (const step of approvalSteps) {
    const selection = authoredSelections.get(step.id!);
    let authoredEnvironment;
    if (selection !== undefined) {
      const path = `scripts/fixtures/kintone-approval/${selection.file}.case.json`;
      const fixture = JSON.parse(readFileSync(join(root, path), 'utf8'));
      assert.equal(step!.run!, originalKintone.run);
      assert.equal(fixture.review.kind, selection.kind);
      assert.equal(fixture.fixture.expected.before.target === null, selection.absent);
      assert.equal(fixture.fixture.expected.after.target === null, selection.kind === 'delete');
      authoredEnvironment = {
        ACTQL_RECORD_APPROVAL_HTTP_CASE: '${{ github.workspace }}/' + path,
        ACTQL_RECORD_APPROVAL_RESULT_NAMES: JSON.stringify([fixture.read.resultName, fixture.effect.resultName]),
      };
    }
    assert.deepEqual(step!.env!, {ACTQL_TEST_PRESERVE_SCRATCH: '1', ...authoredEnvironment});
    assert.equal(step!.if!, "${{ matrix.group == 'connectors' && !cancelled() && steps.client-inputs.outcome == 'success' }}");
    assert.equal(step['continue-on-error'], undefined);
  }
  for (const name of Object.keys(partitions)) for (const step of jobs[name].steps.filter(step => step.name?.startsWith('Test ')))
    assert.deepEqual(step!.env!, {TMPDIR: '${{ github.workspace }}/_build'});
  for (const name of groups.filter(name => name !== 'client-supported-versions')) {
    assert.equal(jobs[name].if, name === scheduledOnly
      ? normal.replace(" && needs.select-targets", " && github.event_name != 'pull_request' && needs.select-targets") : normal);
    assert.equal(jobs[name]['runs-on'], 'ubuntu-24.04');
    assert.equal(jobs[name]['timeout-minutes'], name === 'client-packed' ? 45 : name === 'client-model-packed' ? 20 : 30, name);
    if (name === 'client-packed') {
      assert.equal(jobs[name].strategy!['fail-fast'], false, 'no fail-fast sibling cancellation');
      assert.deepEqual(jobs[name].strategy!.matrix.group, ['connectors', 'infer', 'query-portable-1', 'query-portable-2', 'query-portable-3']);
    } else if (name === 'client-model-packed') {
      assert.equal(jobs[name].strategy!['fail-fast'], false);
      assert.deepEqual(jobs[name].strategy!.matrix.node, ['22.22.0', '24']);
      const steps = jobs[name].steps;
      const inputs = steps.findIndex(step => step.id === 'client-inputs');
      const parent = steps.findIndex(step => step.name === 'Prepare the registered Model evidence parent');
      const consumers = steps.flatMap((step, index) =>
        step.run?.includes('node scripts/test-packed-provider-ai-sdk.mjs') ? [index] : []);
      assert(inputs >= 0 && parent > inputs && consumers.length === 3 && consumers.every(index => index > parent));
      assert.equal(steps[parent].run, 'mkdir -- "$RUNNER_TEMP/client-model-packed"');
    } else if (name === 'client-distribution-mutations') {
      assert.equal(jobs[name].strategy!['fail-fast'], false);
    } else assert.equal(jobs[name].strategy, undefined, 'no fail-fast sibling cancellation');
    for (const step of jobs[name].steps.filter(step => step!.run!)) {
      let preparation;
      if (step.name?.startsWith('Test ')) {
        if (['client-packed', 'client-packed-composition', 'client-distribution-packed', 'client-model-packed'].includes(name)) preparation = 'client-inputs';
        else if (Object.hasOwn(partitions, name)) preparation = 'distribution-preparation';
      }
      if (name === 'client-packed' && step.id === 'table-python') preparation = 'client-inputs';
      if (name === 'client-model-packed' && step.name === 'Prepare the registered Model evidence parent') preparation = 'client-inputs';
      if (name === 'client-packed') {
        const group = /matrix\.group == '([^']+)'/u.exec(step!.if!)?.[1];
        assert(jobs[name].strategy!.matrix.group!.includes(group!));
        const terms = step!.if!.slice(3, -2).split('&&').map(term => term.trim()).sort();
        const ownership = step.id === 'packed-query'
          ? "(matrix.group == 'query-portable-1' || matrix.group == 'query-portable-2' || matrix.group == 'query-portable-3')"
          : `matrix.group == '${group}'`;
        if (step.id === 'packed-table-source-summary') {
          assert.deepEqual(terms, [ownership, 'always()',
            "(steps.table-python.outcome == 'failure' || steps.packed-table-source.outcome == 'failure')"].sort(),
          'only the exact Table failure summary runs after its selected prerequisite or acceptance fails');
        } else assert.deepEqual(terms, [ownership, ...(preparation
          ? ['!cancelled()', `steps.${preparation}.outcome == 'success'`] : []),
        ...(step.id === 'packed-table-source' ? ["steps.table-python.outcome == 'success'"] : [])].sort(),
        'matrix ownership retains the original preparation/current-cancellation barrier');
      } else assert.equal(step!.if!, preparation
        ? '${{ !cancelled() && steps.' + preparation + ".outcome == 'success' }}" : undefined,
      'independent cases require their original successful preparation, not a previous case');
      assert.equal(step['continue-on-error'], undefined);
    }
  }
  assert.deepEqual(jobs['client-salesforce'].needs, ['select-targets']);
  const manifest = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  assert(!manifest.scripts['check:local-node-assets'].includes('test-packed-salesforce-source'),
    'the packed composition acceptance moves from Host into the artifact consumer exactly once');
});

test('packed Native Graph binds both original producers without delaying the portable matrix', () => {
  const job = jobs['client-packed-query-native'];
  assert.deepEqual(job.needs, ['select-targets', 'client-packages', 'native-cli-installed']);
  assert.deepEqual(jobs['client-packed'].needs, ['select-targets', 'client-packages']);
  assert.equal(job.name, 'client-packed (query-native)');
  assert.equal(job['runs-on'], 'ubuntu-24.04');
  assert.equal(job['timeout-minutes'], 45);
  const gate = job.steps.find(step => step!.run! === 'node scripts/native-cli-ci-artifact.mjs');
  const download = job.steps.find(step => step.id === 'native-inputs');
  const query = job.steps.find(step => step.id === 'packed-query-native');
  const producer = jobs['native-cli-installed'];
  assert.equal(producer!.outputs!['artifact-id'], '${{ steps.native_evidence.outputs.artifact-id }}');
  assert.equal(producer.steps.find(step => step.id === 'native_evidence')!.with!.name,
    'native-cli-installed-${{ github.run_id }}-${{ github.run_attempt }}');
  assert.equal(gate!.env!.ARTIFACT_ID, download!.with!['artifact-ids']);
  assert.deepEqual(gate!.env!, {
    ARTIFACT_ID: '${{ needs.native-cli-installed.outputs.artifact-id }}',
    ARTIFACT_RUN_ID: '${{ needs.native-cli-installed.outputs.artifact-run-id }}',
    ARTIFACT_RUN_ATTEMPT: '${{ needs.native-cli-installed.outputs.artifact-run-attempt }}',
    ARTIFACT_SOURCE_SHA: '${{ needs.native-cli-installed.outputs.artifact-source-sha }}',
    EXPECTED_RUN_ID: '${{ github.run_id }}',
    EXPECTED_RUN_ATTEMPT: '${{ github.run_attempt }}',
    EXPECTED_SOURCE_SHA: '${{ github.sha }}',
  });
  assert(job.steps.indexOf(gate!) < job.steps.indexOf(download!));
  assert(job.steps.indexOf(download!) < job.steps.indexOf(query!));
  assert.equal(query!.if!, "${{ !cancelled() && steps.client-inputs.outcome == 'success' && steps.native-inputs.outcome == 'success' }}");
  assert.equal(query!.run!, 'node scripts/test-packed-public-query.mjs --ci-part=native');
  assert.equal(query!.env!.ACTQL_TEST_QUERY_TIMEOUT_MS, '1800000');
  const upload = job.steps[job.steps.indexOf(query!) + 1];
  assert.equal(upload!.if!, "always() && steps.packed-query-native.outputs.evidence-directory != ''");
  assert.equal(upload!.with!.name, 'packed-public-query-native-${{ github.sha }}');
  assert(!job.steps.some(step => /clang|moon build/u.test(step!.run! ?? '')));
});

test('ordinary Local assets reuse tarballs while cold and external builds stay source-backed', () => {
  const {scripts} = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));
  const source = scripts['check:local-node-source-assets'];
  for (const file of ['test-packed-installed-connectors.mjs', 'test-packed-external-connector.mjs',
    'test-packed-external-installed.mjs']) assert(source.includes(file), file);
  assert(!source.includes('test-packed-local-node-assets.mjs'));
  assert.equal(scripts['check:local-node-assets'],
    'npm run check:local-node-source-assets && node scripts/test-packed-local-node-assets.mjs');
  assert.equal(scripts['postcheck:local-node-assets'], 'node scripts/test-packed-sheets.mjs');
  assert(jobs.host.steps.some(step => step!.run! === 'npm run check:local-node-source-assets'));
  assert(!jobs.host.steps.some(step => step!.run! === 'npm run check:local-node-assets'));
  assert(!jobs.host.needs!.includes('client-packages'), 'source checks keep their independent start');
  for (const file of ['test-packed-local-node-assets.mjs', 'test-packed-sheets.mjs']) {
    const body = readFileSync(new URL(file, import.meta.url), 'utf8');
    assert(body.includes('packedClientPackage'));
    assert(!body.includes('delete environment.ACTQL_PACKED_CLIENT_PACKAGES'));
  }
  const assets = readFileSync(new URL('test-packed-local-node-assets.mjs', import.meta.url), 'utf8');
  assert(assets.includes(".resolve('@actql/local-node/runtime')"));
  assert(assets.includes("'adapters/host-node/installed-project-mock.actual.test.mjs'"));
  assert(assets.includes('ACTQL_TEST_PROJECT_COMMON_RUNTIME: installedCommon'));
  assert(assets.includes('requireAllPassed: true'));
  assert(!assets.includes('--test-name-pattern'), 'the installed Mock consumer selects the whole file');
  assert(assets.indexOf("run(process.execPath, ['smoke.mjs'], root)") <
    assets.indexOf('const installedCommon'));
  assert(assets.indexOf('const installedCommon') < assets.indexOf('scratch.passed()'));
});

test('one producer uploads only manifest and tarballs; consumers select its immutable artifact ID', () => {
  const producer = jobs['client-packages'];
  const required = producer.steps.filter(step => step.run?.startsWith('node scripts/packed-client-packages.mjs '));
  assert.equal(required.length, 1, 'The required cohort has one original producer entrance');
  const toolchain = producer.steps.find(step => step.uses === './.github/actions/setup-toolchain');
  const compatTool = producer.steps.find(step => step.with?.['node-version'] === '24.21.0');
  const compat = producer.steps.find(step => step.run?.includes('ACTQL_NODE_ORDINARY_COMPATIBILITY_EXECUTABLE'));
  const sdk = producer.steps.find(step => step!.run! === 'npm ci --prefix packages/provider-ai-sdk --ignore-scripts --legacy-peer-deps');
  assert(toolchain && compatTool && compat && sdk);
  assert(producer.steps.indexOf(compatTool) < producer.steps.indexOf(compat));
  assert(producer.steps.indexOf(compat) < producer.steps.indexOf(toolchain));
  assert(producer.steps.indexOf(toolchain) < producer.steps.indexOf(sdk));
  assert(producer.steps.indexOf(sdk) < producer.steps.indexOf(required[0]));
  const upload = producer.steps.find(step => step.id === 'packages');
  assert(producer.steps.indexOf(required[0]) < producer.steps.indexOf(upload!));
  assert.equal(upload!.uses, 'actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02');
  assert.equal(upload!.with!.name, 'actql-client-packages-${{ github.run_id }}-${{ github.run_attempt }}-${{ github.sha }}');
  assert.equal(upload!.with!['if-no-files-found'], 'error');
  assert.equal(upload!.with!['retention-days'], 7);
  assert.deepEqual(upload!.with!.path.trim().split('\n'), [
    'packed-client-packages.json', ...CLIENT_PACKAGES
      .map(name => `actql-${name}-0.0.0-development.tgz`),
    'optional-provider/packed-client-packages.json',
    'optional-provider/actql-provider-ai-sdk-0.0.0-development.tgz',
  ].map(name => '${{ runner.temp }}/actql-client-packages/' + name));
  assert.deepEqual(producer!.outputs!, {'artifact-id': '${{ steps.packages.outputs.artifact-id }}'});
  for (const name of consumers) {
    assert.deepEqual(jobs[name].needs, ['select-targets', 'client-packages']);
    const download = jobs[name].steps.find(step => step.name === 'Download the exact Client package artifact');
    assert.equal(download!.uses, './.github/actions/download-client-packages');
    assert.deepEqual(download!.with!, {
      'artifact-id': '${{ needs.client-packages.outputs.artifact-id }}',
      path: '${{ runner.temp }}/actql-client-packages',
    });
    assert.equal(jobs[name].env, undefined, 'runner context is unavailable in job-level env');
    assert(!jobs[name].steps.some(step => /cache@/.test(step.uses ?? '')));
  }
});

test('packed evidence uploads remain always-on after their original command', () => {
  const steps = jobs['client-packed'].steps;
  for (const [id, name] of [['packed-infer', 'packed-single-infer'],
    ['packed-infer-evaluation', 'packed-infer-evaluation'],
    ['packed-acquired-infer', 'packed-acquired-infer'],
    ['packed-query', 'packed-public-query'], ['packed-result-description', 'packed-result-description']]) {
    const command = steps.findIndex(step => step.id === id);
    const upload = steps[command + 1];
    assert(command >= 0);
    assert.equal(upload.uses, './.github/actions/upload-packed-query-evidence');
    const group = id.includes('infer') ? 'infer' : id === 'packed-query' ? 'portable' : 'connectors';
    const selectedGroup = id === 'packed-query' ? "(matrix.group == 'query-portable-1' || matrix.group == 'query-portable-2' || matrix.group == 'query-portable-3')" : `matrix.group == '${group}'`;
    assert.equal(upload!.if!, `${selectedGroup} && always() && steps.${id}.outputs.evidence-directory != ''`);
    assert.deepEqual(upload!.with!, {
      directory: '${{ steps.' + id + '.outputs.evidence-directory }}',
      name: id === 'packed-query' ? 'packed-public-${{ matrix.group }}-${{ github.sha }}' : name + '-${{ github.sha }}',
    });
  }
});

test('required packed INFER selects the external provider on only the authenticated Client artifact', () => {
  const job = jobs['client-packed'];
  assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
  assert.equal(job['timeout-minutes'], 45);
  assert(acceptanceGroups.includes('client-packed'));
  const step = job.steps.find(step => step.id === 'packed-registered-external-provider');
  assert(step);
  const input = job.steps.find(step => step.id === 'client-inputs');
  assert(input && job.steps.indexOf(input) < job.steps.indexOf(step!));
  assert.equal(input.uses, './.github/actions/download-client-packages');
  assert.deepEqual(input.with, {
    'artifact-id': '${{ needs.client-packages.outputs.artifact-id }}',
    path: '${{ runner.temp }}/actql-client-packages',
  });
  assert.equal(step!.if!, "${{ matrix.group == 'infer' && !cancelled() && steps.client-inputs.outcome == 'success' }}");
  assert.equal(step['continue-on-error'], undefined);
  assert.equal(step['timeout-minutes'], 6);
  assert.deepEqual(step!.run!.trimEnd().split('\n'), [
    'test "${ACTQL_PACKED_CLIENT_PACKAGES:-}" = "$RUNNER_TEMP/actql-client-packages"',
    'node scripts/test-packed-provider-ai-sdk.mjs "$RUNNER_TEMP/packed-registered-external-provider" --registered-external-only',
  ]);
  const all = Object.values(jobs).flatMap(job => job.steps ?? []);
  assert.deepEqual(all.filter(step => step.run?.includes('--registered-external-only')), [step]);
  const upload = job.steps[job.steps.indexOf(step!) + 1];
  assert.equal(upload!.if!, "${{ always() && matrix.group == 'infer' && steps.client-inputs.outcome == 'success' }}");
  const pinnedUpload = jobs['client-readme-packed'].steps.find(step =>
    step.name === 'Preserve actual functional outcomes and failures');
  assert(pinnedUpload);
  assert.equal(upload.uses, pinnedUpload.uses);
  assert.equal(upload!.with!.name, 'packed-registered-external-provider-${{ github.run_id }}-${{ github.run_attempt }}-${{ github.sha }}');
  const prefix = '${{ runner.temp }}/packed-registered-external-provider/';
  assert.deepEqual(upload!.with!.path.trimEnd().split('\n'), [
    'summary.json', 'cases/*/packages/*packages.json', 'raw/*/*',
    'cases/registered-external/consumer/usage-original.json',
    'cases/registered-external/consumer/usage-receipt.json',
  ].map(path => prefix + path));
  assert.equal(upload!.with!['if-no-files-found'], 'error');
});

test('the original client check succeeds only when every producer and acceptance group succeeds', () => {
  assert.deepEqual(jobs.client.needs, acceptanceGroups);
  assert.match(jobs.client.if!, /always\(\)/u);
  assert.match(jobs.client.if!, /!\(needs\.client-packages\.result == 'skipped'/u);
  assert(jobs.check.needs!.includes('client'));
  const script = jobs.client.steps[0].run!;
  const results = Object.fromEntries(acceptanceGroups.map(name => [name, {result: 'success'}]));
  assert.equal(run(script, {RESULTS: JSON.stringify(results)}).status, 0);
  for (const name of acceptanceGroups) {
    for (const result of ['failure', 'cancelled', 'skipped', 'in_progress', undefined]) {
      const candidate = {...results, [name]: {result}};
      const child = run(script, {RESULTS: JSON.stringify(candidate)});
      assert.equal(child.status, 1, `${name}: ${result}\n${child.stdout}\n${child.stderr}`);
    }
  }
  assert.equal(run(script, {RESULTS: '{}'}).status, 1);
});

test('local commands remain available for each independently retryable group', () => {
  for (const name of [...consumers, 'client-salesforce']) {
    const child = spawnSync(process.execPath, ['scripts/local-checks.mjs', 'run', name, '--dry-run'], {cwd: root, encoding: 'utf8'});
    assert.equal(child.status, 0, child.stderr);
    for (const command of runs(name)) {
      if (command === 'npm ci' || command === 'npm ci --prefix packages/provider-ai-sdk --ignore-scripts --legacy-peer-deps') {
        assert(!child.stdout.includes(command), 'Local checks retain installed dependencies');
      } else assert(child.stdout.includes(name === 'client-packed'
        ? command.replace('${{ matrix.query-part }}', 'portable') : command));
    }
  }
});

// Empty artifact-ids would make the upstream action select every artifact.
// This guard also accepts the original producer ID in a consumer-only retry.
test('download fails closed before the action for empty, malformed or multiple IDs', () => {
  const action = parse(readFileSync(new URL('../.github/actions/download-client-packages/action.yml', import.meta.url), 'utf8')) as {runs: {using: string; steps: WorkflowStep[]}};
  assert.equal(action.runs.using, 'composite');
  const guards = action.runs.steps.filter(step => Object.hasOwn(step!.env! ?? {}, 'ARTIFACT_ID'));
  const downloads = action.runs.steps.filter(step => step.uses?.startsWith('actions/download-artifact@'));
  assert.equal(guards.length, 1, 'The exact artifact ID has one required guard');
  assert.equal(downloads.length, 1, 'The original artifact is downloaded once');
  const [guard] = guards, [download] = downloads;
  assert(action.runs.steps.indexOf(guard) < action.runs.steps.indexOf(download));
  assert.equal(guard.env!.ARTIFACT_ID, '${{ inputs.artifact-id }}');
  assert.equal(guard.if, undefined);
  assert.equal(guard['continue-on-error'], undefined);
  assert.equal(download!.if!, undefined, 'download requires the preceding guard to succeed');
  assert.equal(download['continue-on-error'], undefined);
  assert.equal(download.uses, 'actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093');
  assert.deepEqual(download!.with!, {'artifact-ids': '${{ inputs.artifact-id }}', path: '${{ inputs.path }}', 'merge-multiple': true});
  for (const id of ['', ' ', '0', '-1', '01', '1,2', '1\n2', 'undefined', '1.2', '1e3', '${{ missing }}']) {
    assert.equal(run(guard.run!, {ARTIFACT_ID: id}).status, 1, JSON.stringify(id));
  }
  for (const attempt of ['1', '2']) {
    assert.equal(run(guard.run!, {ARTIFACT_ID: '987654321', GITHUB_RUN_ATTEMPT: attempt}).status, 0);
  }
});

test('runner-private package/cache environment is set only after successful download', t => {
  const action = parse(readFileSync(new URL('../.github/actions/download-client-packages/action.yml', import.meta.url), 'utf8')) as {runs: {using: string; steps: WorkflowStep[]}};
  const setters = action.runs.steps.filter(step => Object.hasOwn(step!.env! ?? {}, 'PACKAGES_PATH'));
  const downloads = action.runs.steps.filter(step => step.uses?.startsWith('actions/download-artifact@'));
  assert.equal(setters.length, 1, 'Verified package inputs have one environment publisher');
  assert.equal(downloads.length, 1);
  const [step] = setters;
  const prefetch = action.runs.steps.find(candidate =>
    candidate.name === 'Prefetch the locked Local transport for offline installs');
  assert(prefetch);
  assert(action.runs.steps.indexOf(downloads[0]) < action.runs.steps.indexOf(prefetch));
  assert(action.runs.steps.indexOf(prefetch) < action.runs.steps.indexOf(step!));
  assert.equal(prefetch.if, undefined);
  assert.equal(prefetch['continue-on-error'], undefined);
  assert.equal(prefetch.run,
    'node --experimental-strip-types scripts/prepare-packed-client-install-cache.mts "$RUNNER_TEMP/actql-npm-cache"');
  assert.equal(step!.if!, undefined);
  assert.equal(step['continue-on-error'], undefined);
  assert.equal(step!.env!.PACKAGES_PATH, '${{ inputs.path }}');
  const scratch = mkdtempSync(join(tmpdir(), 'client-ci-env-'));
  t.after(() => rmSync(scratch, {recursive: true, force: true}));
  const environment = join(scratch, 'github-env');
  const packages = join(scratch, 'artifact');
  assert.equal(run(step!.run!, {PACKAGES_PATH: packages, GITHUB_ENV: environment, RUNNER_TEMP: scratch}).status, 0);
  assert.equal(readFileSync(environment, 'utf8'),
    `ACTQL_PACKED_CLIENT_PACKAGES=${packages}\nACTQL_TEST_NPM_CACHE=${scratch}/actql-npm-cache\n`);
  for (const job of Object.values(jobs)) {
    for (const value of Object.values(job.env ?? {})) {
      assert(!/\$\{\{[^}]*\brunner\./u.test(String(value)), 'runner context cannot be resolved before assigning a job runner');
    }
  }
});

test('ordinary Client prefetch admits only the same exactly locked Local transport', () => {
  const local = JSON.parse(readFileSync(new URL('../packages/local-node/package.json', import.meta.url), 'utf8'));
  const lock = JSON.parse(readFileSync(new URL('../package-lock.json', import.meta.url), 'utf8'));
  const version = local.dependencies.undici;
  const original = lock.packages['node_modules/undici'];
  assert.deepEqual(lockedClientTransport(local, lock),
    {specifier: `undici@${version}`, file: `undici-${version}.tgz`, integrity: original.integrity});
  assert.throws(() => lockedClientTransport({dependencies: {undici: `^${version}`}}, lock), /exact Local transport/u);
  for (const [patch, issue] of [
    [{version: '1.2.3'}, /exact Local transport/u],
    [{resolved: 'https://foreign.invalid/undici.tgz'}, /canonical locked Undici tar URL/u],
    [{integrity: 'sha256-foreign'}, /SHA-512 integrity/u],
  ]) assert.throws(() => lockedClientTransport(local,
    {packages: {'node_modules/undici': {...original, ...patch}}}), issue);
});

test('admission-only flags narrow the existing Source case without ordinary Effect or Model selection', () => {
  const script = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  for (const flag of ['--admission-only', '--admission-https-only']) {
    assert.deepEqual(fixtureSelection(script, [flag],
      '{targetReadApprovalEnabled, compositionCases, optionalCases}'), {
      targetReadApprovalEnabled: false, compositionCases: ['source'], optionalCases: [],
    });
  }
});

// Pure fixture observation controls. These execute no Client, Host or Journal.
test('packed checkpoint observation covers the configured retry inside the original child budget', () => {
  for (const lease of [1000,10000]) {
    const actual=checkpointObservationSchedule(lease);
    assert.ok(Number.isSafeInteger(actual.pollMs)&&actual.pollMs>0);
    assert.ok(Number.isSafeInteger(actual.polls)&&actual.polls>0);
    assert.ok(actual.retryMs>=lease);
    assert.ok(actual.polls*actual.pollMs>=2*actual.retryMs);
    assert.ok(3*actual.polls*actual.pollMs<120000);
  }
  for (const invalid of [undefined,0,-1,999,1000.5,20000]) assert.throws(()=>checkpointObservationSchedule(invalid as number));
});

test('packed checkpoint first diagnostic and public pending observations cannot overwrite each other', () => {
  const records: CheckpointRecords=[],events: string[]=[];
  const record=(kind: string,data: object)=>checkpointObservationRecord(records,kind,data);
  const observe=createCheckpointFaultObserver(records,record,name=>events.push(name+'\n'));
  record('first-lookup', {kind: 'held', state: 'resuming'});
  observe('resume_claimed', {generation: 1});
  observe('resume_failed', {code: 'OriginalResumeFailure'});
  observe('sweep_failed', {code: 'LaterDifferentFailure'});
  observe('resume_claimed', {generation: 2});
  observe('run_observed', {});
  record('first-lookup', {kind: 'found'});
  assert.deepEqual(records.find(item => item.kind === 'first-lookup')!.data, {kind: 'held', state: 'resuming'});
  assert.deepEqual(records.find(item => item.kind === 'first-resume-failure')!.data,
    {event: 'resume_failed', code: 'OriginalResumeFailure'});
  assert.deepEqual(records.find(item => item.kind === 'resume-claim-after-failure')!.data, {generation: 2});
  assert(records.some(item => item.kind === 'run-observed-after-failure'));
  assert.equal(records.some(item => item.kind === 'busy'), false, 'a held lookup is not a typed busy cause');
  assert.deepEqual(events, ['resume_claimed\n', 'resume_failed\n', 'sweep_failed\n',
    'resume_claimed\n', 'run_observed\n']);
});

test('packed checkpoint close records actual return and preserves the first pending failure', async () => {
  const records: CheckpointRecords = [], record = (kind: string, data: object) => records.push({kind, data});
  let release: (() => void) | undefined;
  const first = {close() {assert.equal(this, first); return new Promise<void>(resolve => {release = resolve;});}};
  const closedClients=new WeakSet();
  const closing=closeCheckpointClient(first,closedClients,record,'first');
  assert.deepEqual(records, [{kind: 'close-attempt:first', data: {first: true}}]);
  release!(); await closing;
  assert.deepEqual(records.at(-1), {kind: 'close-returned:first', data: {first: true}});
  const failure = Object.assign(new Error('same pending cleanup'), {code: 'ClientCleanupPending'});
  const pending = {close() {assert.equal(this, pending); throw failure;}};
  await assert.rejects(closeCheckpointClient(pending,closedClients,record,'pending'),error=>error===failure);
  assert.deepEqual(records.at(-1), {kind: 'close-failed:pending',
    data: {first: true, name: null, code: 'ClientCleanupPending'}});
  assert.equal(records.some(item => item.kind === 'close-returned:pending'), false);
});

test('packed checkpoint failure capture reads only own scalar DATA without getters or opaque causes', () => {
  const capture=checkpointFailureData;
  let reads = 0;
  const error = new Error('original scalar code');
  Object.defineProperty(error, 'code', {get() {reads++; throw new Error('must not run');}});
  Object.defineProperty(error, 'cause', {get() {reads++; throw new Error('opaque cause');}});
  assert.deepEqual(capture(error), {name: null, code: null});
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('opaque proxy');}});
  for (const value of [proxy, undefined, null, 1, 'failure']) {
    assert.deepEqual(capture(value), {name: null, code: null});
  }
  assert.equal(reads, 0);
  assert.deepEqual(capture({name: 'OriginalPublicFailure', code: 'UnexpectedOriginalCode'}),
    {name: 'OriginalPublicFailure', code: 'UnexpectedOriginalCode'});
});

test('packed checkpoint dispatch capture excludes messages, identities, getters and opaque values', () => {
  const capture=checkpointDispatchFailureData;
  let reads = 0;
  const getter = {get() {reads++; throw new Error('must not inspect');}};
  const detail = Object.create({primaryCode: 'InheritedCode', issueTag: 1});
  for (const key of ['primaryCode', 'code', 'issueTag', 'nestedIssueTag', 'ref', 'cause']) {
    Object.defineProperty(detail, key, getter);
  }
  assert.deepEqual(capture(detail), {});
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('opaque');}});
  for (const value of [proxy, undefined, null, 1, 'failure', () => {}]) {
    assert.equal(capture(value), undefined);
  }
  const original = {primaryCode: 'OriginalFailure:Preparation', issueTag: 12, nestedIssueTag: 5,
    code: 'private message', message: 'private payload', ref: {opaque: true}, cause: proxy};
  const data = capture(original);
  assert.deepEqual(data, {primaryCode: 'OriginalFailure:Preparation', issueTag: 12, nestedIssueTag: 5});
  assert(Object.isFrozen(data));
  original.primaryCode = 'LaterFailure';
  assert.equal(data.primaryCode, 'OriginalFailure:Preparation');
  for (const primaryCode of ['', 'private message', 'X'.repeat(129), proxy, 1]) {
    assert.deepEqual(capture({primaryCode}), {});
  }
  for (const issueTag of [-1, 65536, 1.5, NaN, Infinity, '12', proxy]) {
    assert.deepEqual(capture({issueTag, nestedIssueTag: issueTag}), {});
  }
  assert.deepEqual(capture({issueTag: 0, nestedIssueTag: 65535}), {issueTag: 0, nestedIssueTag: 65535});
  assert.equal(reads, 0);
});

test('packed checkpoint emitted codes retain only exact authored labels without promoting a primary', () => {
  const capture=checkpointDispatchFailureData;
  for (const code of ['InstalledManagedComputeRunUnavailable', 'CapturedRunPublicationFailed']) {
    assert.deepEqual(capture({code}), {emittedCode: code});
  }
  for (const code of ['PrivateButIdentifierShaped', 'private message', 'ClientDispatchFailed',
    'InstalledManagedComputeRunUnavailable:private-value', '', 1,
    {toString() {throw new Error('must not coerce');}}]) assert.deepEqual(capture({code}), {});

});

test('packed checkpoint first dispatch hooks retain no capabilities and do not repeat', () => {
  const records: CheckpointRecords=[],events: string[]=[];
  const observe=createCheckpointFaultObserver(records,
    (kind,data)=>checkpointObservationRecord(records,kind,data),name=>events.push(name+'\n'));
  const opaque = new Proxy({}, {get() {throw new Error('must not inspect original capability');}});
  for (let index = 0; index < 100; index++) {
    assert.equal(observe('dispatch_reserved', opaque), undefined);
    assert.equal(observe('physical_start_reserved', opaque), undefined);
  }
  assert.deepEqual(records, [{kind: 'first-dispatch_reserved', data: {}},
    {kind: 'first-physical_start_reserved', data: {}}]);
  assert.equal(events.length, 200, 'the original event log remains unchanged');
});

test('packed checkpoint observes only the existing dispatch event and preserves its first DATA', () => {
  const records: CheckpointRecords=[];
  const observe=createCheckpointDispatchObserver((kind,data)=>checkpointObservationRecord(records,kind,data));
  const opaque = new Proxy({}, {get() {throw new Error('must not read unrelated events');}});
  assert.equal(observe('resume_failed', opaque), undefined);
  assert.equal(observe('dispatch_settlement_failed', opaque), undefined);
  assert.equal(observe('dispatch_failed', null), undefined);
  assert.equal(observe('dispatch_failed', {primaryCode: 'OriginalFailure', issueTag: 12}), undefined);
  for (let index = 0; index < 100; index++) observe('dispatch_failed', {primaryCode: 'LaterFailure'});
  assert.deepEqual(records, [{kind: 'diagnostic:dispatch_failed',
    data: {primaryCode: 'OriginalFailure', issueTag: 12}}]);
});

test('Client distribution retains public foundation history for its unchanged historical SDK refusals', () => {
  const checkout = jobs['client-distribution'].steps.find(step =>
    step.uses?.startsWith('actions/checkout@'));
  assert.equal(checkout!.with!['persist-credentials'], false);
  assert.equal(checkout!.with!['fetch-depth'], 0);
});

// Execute only the authored fixture's account guard. No runtime, Store,
// historical record, signing key or operational writer is imported here.
test('synthetic held Salesforce fixture retains distinct Host observation and Run entries', () => {
  const source = readFileSync(new URL('./fixtures/synthetic-historical-held-salesforce.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const definition = tree.body.find(node => node.type === 'FunctionDeclaration' &&
    (node.id as Identifier).name === 'assertSyntheticSalesforceHostAccount');
  assert(definition);
  const check = new Function('assert', source.slice(definition.start, definition.end) +
    ';return assertSyntheticSalesforceHostAccount;')(assert);
  const entries = [{entry_id: 'host-results', outcome: 'allow', operation: {any_of: ['read']}},
    {entry_id: 'host-run', outcome: 'allow', operation: {any_of: ['write']}}];
  check({entries});
  for (const invalid of [entries.slice(1), [entries[1], entries[0]],
    [entries[0], {...entries[1], outcome: 'delegate'}],
    [{...entries[0], operation: {any_of: ['write']}}, entries[1]],
    [entries[0], {...entries[1], operation: {any_of: ['read']}}]]) {
    assert.throws(() => check({entries: invalid}), {code: 'ERR_ASSERTION'});
  }
});

test('packed Checkpoint owner reads only the original Program named Results', () => {
  const source = readFileSync(new URL('./test-packed-client-checkpoint.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  let template;
  (function visit(node: AnyNode) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'TemplateLiteral' && node.quasis[0].value.cooked!.includes('const installation = {')) {
      assert.equal(template, undefined); template = node;
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    }
  })(tree);
  assert(template);
  const generated = new Function('hostCapacityPolicy', 'return (' +
    source.slice(template.start, template.end) + ');')({});
  const actor = parseJavaScript(generated, {ecmaVersion: 'latest', sourceType: 'module'});
  const declaration = (name: string) => actor.body.filter(node => node.type === 'VariableDeclaration')
    .flatMap(node => node.declarations).find(node => (node.id as Identifier).name === name)?.init;
  const configuration = declaration('configuration'), tokens = declaration('tokens');
  assert(configuration && tokens);
  const userInfo = () => ({username: 'fixture-owner'});
  const retainedTokens = new Function('userInfo', 'return (' +
    generated.slice(tokens.start, tokens.end) + ');')(userInfo);
  assert.equal(retainedTokens.get('owner-token'), userInfo().username);
  assert.notEqual(retainedTokens.get('stranger-token'), userInfo().username);
  const configure = new Function('outcome', 'canonical', 'userInfo', 'process',
    'return (' + generated.slice(configuration.start, configuration.end) + ');');
  for (const [acquired, path] of [[false, '../packages/sdk/fixtures/values.json'],
    [true, '../adapters/connectors/duckdb/node/examples/program.json']] as const) {
    const original = JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf8'));
    const resources = [...Object.keys(original.results).map(name => 'result/' + name), 'run'].sort();
    const actorProcess = {env: {ACQUIRED: acquired ? '1' : '0'}};
    assert.equal(configure('missing', canonicalText, userInfo, actorProcess), undefined);
    for (const outcome of ['allow', 'deny', 'delegate']) {
      const account = JSON.parse(configure(outcome, canonicalText, userInfo, actorProcess));
      const read = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'owner-run-result-read');
      assert.deepEqual(read, {entry_id: 'owner-run-result-read', exclusions: [],
        connection: {any_of: ['actql-remote-host']}, operation: {any_of: ['read']},
        outcome: 'allow', principal: {any_of: [userInfo().username]},
        resource: {any_of: resources}});
      assert(!read.resource.any_of.includes('result/other'));
      const write = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'run-acceptance');
      assert.equal(write.outcome, outcome);
      assert.deepEqual(write.operation, {any_of: ['write']});
    }
  }
});

test('packed Checkpoint Source publication shares its explicit installed Host policy', async () => {
  const source = readFileSync(new URL('./test-packed-client-checkpoint.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const declarations = new Map<string, VariableDeclaration>();
  let publication, hostTemplate;
  (function visit(node: AnyNode) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'VariableDeclaration' && node.declarations.length === 1 &&
        ['base', 'sourceBaseEnvironment', 'hostCapacityPolicy'].includes((node.declarations[0].id as Identifier)?.name)) {
      const name = (node.declarations[0].id as Identifier).name;
      assert.equal(declarations.has(name), false);
      declarations.set(name, node);
    }
    if (node.type === 'AssignmentExpression' && node.left.type === 'MemberExpression' &&
        ((node.left as MemberExpression).object as Identifier).name === 'environment' && ((node.left as MemberExpression).property as Identifier).name === 'host_policy_profile') {
      assert.equal(publication, undefined); publication = node;
    }
    if (node.type === 'TemplateLiteral' && node.quasis[0].value.cooked!.includes('const installation = {')) {
      assert.equal(hostTemplate, undefined); hostTemplate = node;
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    }
  })(tree);
  assert(publication && hostTemplate);
  const wire = readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8');
  const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
  const baseName = declarations.has('sourceBaseEnvironment') ? 'sourceBaseEnvironment' : 'base';
  const bindings = [baseName, ...(declarations.has('hostCapacityPolicy') ? ['hostCapacityPolicy'] : [])].map(name => {
    const declaration = declarations.get(name);
    assert(declaration, `Missing shared installed policy binding: ${name}`);
    return source.slice(declaration.start, declaration.end);
  }).join('\n');
  const prepare = new AsyncFunction('root', 'readFile', 'join', bindings +
    `\nreturn {sourceBaseEnvironment: ${baseName}, hostCapacityPolicy: typeof hostCapacityPolicy === 'undefined' ? undefined : hostCapacityPolicy};`);
  const selected = await prepare('/app', async (path: string, encoding: 'utf8') => {
    assert.equal(path, '/app/node_modules/@actql/local-node/spec/local-check-environment.json');
    assert.equal(encoding, 'utf8'); return wire;
  }, join);
  const published = JSON.parse(readFileSync(new URL('../adapters/host-node/fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  new Function('environment', baseName,
    source.slice(publication.start, publication.end))(published, selected.sourceBaseEnvironment);
  delete published.evidence_bundle_cid;
  published.evidence_bundle_cid = contentCid(published);
  const generated = new Function('hostCapacityPolicy', 'return (' +
    source.slice(hostTemplate.start, hostTemplate.end) + ');')(selected.hostCapacityPolicy);
  const generatedTree = parseJavaScript(generated, {ecmaVersion: 'latest', sourceType: 'module'});
  const installation = (generatedTree.body.find(node => node.type === 'VariableDeclaration' &&
    (node.declarations[0].id as Identifier).name === 'installation') as VariableDeclaration).declarations[0].init;
  const options = new Function('process', 'configuration', 'tokens', 'decide', 'mark', 'readFileSync',
    'return (' + generated.slice(installation!.start, installation!.end) + ');')(
    {env: {STATE: '/state', ACQUIRED: '1'}, cwd: () => '/app'}, undefined, new Map(), undefined, () => {}, () => 'fixture-key');
  const originalPolicy = Object.freeze({});
  const moon: FixturePolicyRuntime = {
    clientLocalResourcePolicyOriginal: () => originalPolicy,
    clientLocalResourcePolicyRowCeiling(value: object) {assert.equal(value, originalPolicy); return 2097152;},
    clientLocalResourcePolicyModelRequestByteCeiling(value: object) {assert.equal(value, originalPolicy); return 65536n;},
    clientProgramCheckEnvironment: () => ({}),
  };
  const actualHost = selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime, wire.trimEnd(), options.hostCapacityPolicy);
  const composed = composeInstalledCheckEnvironment(moon, actualHost, actualHost, canonicalText(published));
  assert.deepEqual(JSON.parse(composed).host_policy_profile, published.host_policy_profile);
  assert.deepEqual(options.hostCapacityPolicy, selected.sourceBaseEnvironment.host_policy_profile.capacity);
  const defaultHost = selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime, wire.trimEnd());
  assert.throws(() => composeInstalledCheckEnvironment(moon, defaultHost, defaultHost, canonicalText(published)),
    error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
  const foreign = structuredClone(published);
  foreign.host_policy_profile.capacity.max_artifact_rows += 1;
  delete foreign.evidence_bundle_cid; foreign.evidence_bundle_cid = contentCid(foreign);
  assert.throws(() => composeInstalledCheckEnvironment(moon, actualHost, actualHost, canonicalText(foreign)),
    error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
});

test('historical Checkpoint identities retain the same explicit Host policy', () => {
  const wrapper = readFileSync(new URL('./test-packed-client-checkpoint.mjs', import.meta.url), 'utf8');
  assert.match(wrapper, /hostCapacityPolicy: installation\.hostCapacityPolicy,/);
  const hash = (bytes: string | Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
  const originalRoot = '/original-selected-root', principalId = 'fixture-owner';
  const raw = JSON.parse(readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8'))
    .host_policy_profile.capacity;
  const expression = (source: string, name: string) => {
    const found = [];
    (function visit(node: AnyNode) {
      if (!node || typeof node !== 'object') return;
      if (node.type === 'VariableDeclarator' && (node.id as Identifier)?.name === name) found.push(node.init);
      for (const value of Object.values(node)) {
        if (Array.isArray(value)) value.forEach(visit);
        else if (value && typeof value === 'object') visit(value);
      }
    })(parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}));
    assert.equal(found.length, 1, name);
    return source.slice(found[0]!.start, found[0]!.end);
  };
  for (const name of ['values', 'query']) {
    const source = readFileSync(new URL(`./fixtures/synthetic-historical-held-${name}.mjs`, import.meta.url), 'utf8');
    const selected = new Function('hostCapacityPolicy',
      `return (${expression(source, 'effectiveHostCapacityPolicy')});`);
    const scope = new Function('root', 'principalId', 'effectiveHostCapacityPolicy', 'hash', 'cid',
      `return (${expression(source, 'authorityScopeCid')});`);
    const original = hash(JSON.stringify({version: 'actql-local-owner-scope/0.1', root: originalRoot, principalId}));
    assert.equal(scope(originalRoot, principalId, selected(undefined), hash, contentCid), original);
    const expected = {max_graph_construction_edges: 1000, max_graph_construction_input_rows: 1000,
      max_graph_construction_nodes: 1000, ...raw};
    assert.deepEqual(selected(raw), expected);
    const scoped = scope(originalRoot, principalId, selected(raw), hash, contentCid);
    assert.equal(scoped, hash(JSON.stringify({version: 'actql-local-owner-scope/0.1',
      root: originalRoot, principalId, hostCapacityPolicyCid: contentCid(expected)})));
    assert.notEqual(scoped, original);
    assert.notEqual(scope(originalRoot, principalId,
      selected({...raw, max_artifact_rows: raw.max_artifact_rows + 1}), hash, contentCid), scoped);
  }
  const values = readFileSync(new URL('./fixtures/synthetic-historical-held-values.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(values, {ecmaVersion: 'latest', sourceType: 'module'});
  const assignments = [];
  (function visit(node: AnyNode) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'AssignmentExpression' && ((node.left as MemberExpression).property as Identifier | undefined)?.name === 'capacity' &&
        (((node.left as MemberExpression).object as MemberExpression).property as Identifier | undefined)?.name === 'host_policy_profile' &&
        (((node.left as MemberExpression).object as MemberExpression).object as Identifier | undefined)?.name === 'environmentBody') assignments.push(node.right);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    }
  })(tree);
  assert.equal(assignments.length, 1);
  const normalized = {max_graph_construction_edges: 1000, max_graph_construction_input_rows: 1000,
    max_graph_construction_nodes: 1000, ...raw};
  const bindingCapacity = new Function('environmentBody', 'effectEnvironmentWire', 'effectiveHostCapacityPolicy',
    `return (${values.slice(assignments[0].start, assignments[0].end)});`)(
    {host_policy_profile: {capacity: raw}}, undefined, normalized);
  assert.deepEqual(bindingCapacity, normalized);
});

test('packed Query Source Hosts and reopens retain the published fixture policy', async () => {
  const source = readFileSync(new URL('./test-node-client-package.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  function nodes<Type extends AnyNode>(tree: AnyNode, predicate: (node: AnyNode) => boolean): Type[] {
    const found: Type[] = [];
    (function visit(node: AnyNode) {
      if (!node || typeof node !== 'object') return;
      if (predicate(node)) found.push(node as Type);
      for (const value of Object.values(node)) {
        if (Array.isArray(value)) value.forEach(visit);
        else if (value && typeof value === 'object') visit(value);
      }
    })(tree);
    return found;
  }
  const baseWire = readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8');
  const start = source.indexOf('const sourceCatalog = await readFile(');
  const end = source.indexOf('const compileCapturedQuery = ', start);
  assert(start > 0 && end > start);
  const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
  const prepare = new AsyncFunction('root', 'repository', 'readFile', 'join', 'assert', 'machineCid',
    source.slice(start, end) + '\nreturn sourceEnvironment;');
  const published = await prepare('/app', root, async (path: string, encoding: 'utf8') => {
    assert.equal(encoding, 'utf8');
    if (path === '/app/node_modules/@actql/local-node/spec/local-check-environment.json') return baseWire;
    assert.equal(path, join(root, 'src/query_integration/query_amount_catalog_wbtest.mbt'));
    return readFile(path, encoding);
  }, join, assert, machineCid);
  const profileBindings = nodes<VariableDeclarator>(tree, node => node.type === 'VariableDeclarator' &&
    (node.id as Identifier).name === 'sourceProfilePath');
  assert.equal(profileBindings.length, 1);
  assert.equal(((profileBindings[0].init as CallExpression).callee as Identifier).name, 'join');
  assert.equal(((profileBindings[0].init as CallExpression).arguments[1] as Literal).value, 'source-profile.json');
  const profiles = nodes<CallExpression>(tree, node => node.type === 'CallExpression' && (node.callee as Identifier).name === 'writeFile' &&
    node.arguments[0]?.type === 'Identifier' && node.arguments[0].name === 'sourceProfilePath');
  assert.equal(profiles.length, 1);
  const profile = (profiles[0].arguments[1] as CallExpression).arguments[0] as ObjectExpression;
  const wireNode = (profile.properties.find(property => ((property as Property).key as Identifier).name === 'checkEnvironmentWire') as Property).value;
  const publishedWire = new Function('canonicalText', 'sourceEnvironment',
    'return (' + source.slice(wireNode.start, wireNode.end) + ');')(canonicalText, published);
  const authorization = nodes<VariableDeclarator>(tree, node => node.type === 'VariableDeclarator' &&
    (node.id as Identifier).name === 'remoteAuthorization');
  assert.equal(authorization.length, 1);
  const remoteAuthorization = new Function('userInfo',
    'return (' + source.slice(authorization[0].init!.start, authorization[0].init!.end) + ');')(
    () => ({username: 'fixture-operator'}));
  const originalPolicy = Object.freeze({});
  const moon: FixturePolicyRuntime = {
    clientLocalResourcePolicyOriginal: () => originalPolicy,
    clientLocalResourcePolicyRowCeiling(value: object) {assert.equal(value, originalPolicy); return 2097152;},
    clientLocalResourcePolicyModelRequestByteCeiling(value: object) {assert.equal(value, originalPolicy); return 65536n;},
    clientProgramCheckEnvironment: () => ({}),
  };
  let checked = 0;
  function checkOptions(text: string, node: AnyNode, policy: unknown, embedded: boolean) {
    const options = new Function('hostCapacityPolicy', 'root', 'join', 'sourceProfilePath', 'process',
      'remoteAuthorization', 'readFileSync',
      'return (' + text.slice(node.start, node.end) + ');')(policy, '/app', join, '/app/source-profile.json',
      {env: {}, cwd: () => '/app'}, remoteAuthorization, (path: string, encoding: 'utf8') => {
        assert.equal(path, 'remote-authorization.json'); assert.equal(encoding, 'utf8');
        return JSON.stringify(remoteAuthorization);
      });
    if (!embedded) assert.deepEqual(options.authorization, remoteAuthorization);
    const selected = embedded ? options.installation?.hostCapacityPolicy : options.hostCapacityPolicy;
    const effective = selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime, baseWire.trimEnd(), selected);
    const composed = composeInstalledCheckEnvironment(moon, effective, effective, publishedWire);
    assert.deepEqual(JSON.parse(composed).host_policy_profile, published.host_policy_profile);
    assert.deepEqual(selected, published.host_policy_profile.capacity);
    checked++;
  }
  const remote = nodes<CallExpression>(tree, node => node.type === 'CallExpression' &&
    (node.callee as Identifier).name === 'openInstalledRemoteHttpHost');
  assert.equal(remote.length, 1);
  checkOptions(source, remote[0].arguments[0], published.host_policy_profile.capacity, false);
  for (const file of ['smoke.mjs', 'restart.mjs', 'restart-remote-host.mjs']) {
    const writers = nodes<CallExpression>(tree, node => node.type === 'CallExpression' && (node.callee as Identifier).name === 'writeFile' &&
      node.arguments[0]?.type === 'CallExpression' && node.arguments[0].arguments.some(
        arg => arg.type === 'Literal' && arg.value === file));
    assert.equal(writers.length, 1);
    const template = writers[0].arguments[1] as TemplateLiteral;
    assert.equal(template.expressions.length, 0);
    const text = template.quasis[0].value.cooked!;
    const actor = parseJavaScript(text, {ecmaVersion: 'latest', sourceType: 'module'});
    const bindings = actor.body.filter(node => node.type === 'VariableDeclaration' &&
      (node.declarations[0].id as Identifier).name === 'hostCapacityPolicy');
    assert(bindings.length <= 1);
    const policy = bindings.length === 0 ? undefined : new Function('readFileSync',
      text.slice(bindings[0].start, bindings[0].end) + '\nreturn hostCapacityPolicy;')((path: string, encoding: 'utf8') => {
      assert.equal(path, 'source-profile.json'); assert.equal(encoding, 'utf8');
      return JSON.stringify({checkEnvironmentWire: publishedWire});
    });
    const calls = nodes<CallExpression>(actor, node => node.type === 'CallExpression' &&
      ['connect', 'runApplication', 'runAcquiredApplication', 'openInstalledRemoteHttpHost'].includes((node.callee as Identifier).name) &&
      node.arguments[0]?.type === 'ObjectExpression');
    for (const call of calls) {
      const properties = (call.arguments[0] as ObjectExpression).properties as Property[];
      const value = (name: string) => properties.find(property => (property.key as Identifier).name === name)?.value;
      const embedded = (call.callee as Identifier).name !== 'openInstalledRemoteHttpHost';
      if (embedded && ((value('mode') as Literal | undefined)?.value !== 'local' || value('endpoint') !== undefined)) continue;
      checkOptions(text, call.arguments[0], policy, embedded);
    }
  }
  assert.equal(checked, 7, 'initial, projection, acquired, variant and both restart Host openings');
  assert.throws(() => composeInstalledCheckEnvironment(moon,
    selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime, baseWire.trimEnd()),
    selectInstalledLocalMaterializationEnvironment(moon as LocalPolicyRuntime, baseWire.trimEnd()), publishedWire),
  error => (error as HookFault).code === 'InstalledCheckEnvironmentConflict' && (error as HookFault).cause === 'EnvironmentBase');
});

// Actual SDK admission with explicit Host wire replies, not installed execution
// or physical-stop acceptance. The callers are extracted from the packed scripts.
test('packed terminal cancellation keeps the SDK attempt and original terminal fact separate', async t => {
  const {connectInProcess} = await import('../packages/sdk/host-port.mjs') as {connectInProcess: SyncFixtureConnect};
  const source = readFileSync(new URL('./test-node-client-package.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const writer = tree.body.map(node => ((node as ExpressionStatement).expression as AwaitExpression | undefined)?.argument as CallExpression | undefined).find(node =>
    (node?.callee as Identifier | undefined)?.name === 'writeFile' && (node!.arguments[0] as CallExpression | undefined)?.arguments?.some(
      value => (value as Literal).value === 'smoke.mjs'));
  assert(writer);
  assert.equal((writer.arguments[1] as TemplateLiteral).expressions.length, 0);
  const actor = (writer.arguments[1] as TemplateLiteral).quasis[0].value.cooked!;
  const segments = [
    ['execution', "assert.deepEqual(rows, [{id: 1}, {id: 2}]);",
      "await assert.rejects(execution.result('answer').all({maxRows: 1}),"],
    ['acquiredStarted', "assert.deepEqual(await acquiredStarted.result('b').all(), acquiredLocal.b);",
      "writeFileSync('acquired-local-ref.json',"],
  ];
  for (const [name, before, after] of segments) {
    const start = actor.indexOf(before), end = actor.indexOf(after, start);
    assert(start >= 0 && end > start);
    const check = new Function('assert', name, 'return (async () => {' +
      actor.slice(start + before.length, end) + '})();');
    async function fixture({physicalStop = 'confirmed', foreign = false} = {}) {
      const calls: string[] = [], ref = {namespaceId: 'packed-terminal',
        authorityScopeCid: 'sha256:' + 'a'.repeat(64), runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
      const client = await connectInProcess({mode: 'local', owner: 'local'}, {perform(operation, body) {
        if (operation === 'connect') return {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
          durability: 'durable', scopeRef: 'packed-terminal', capabilities: [], limits: {
            maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
            maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
        if (operation === 'close') return;
        calls.push(operation);
        if (operation === 'attach') return {ref, durability: 'durable', revision: 1};
        assert.deepEqual(body.ref, ref);
        if (operation === 'status') return {version: 'actql-run-state/0.1', run_id: 'terminal', revision: 41,
          status: 'succeeded', updated_at: '2026-10-09T00:00:00.000Z', next_action: {kind: 'none'},
          result_available: false, result_availability: {answer: {state: 'unavailable', reason: 'not_published',
            observed_at: '2026-10-09T00:00:00.000Z'}},
          control: {revision: 19, cancellation_requested: false, physical_stop: physicalStop}};
        assert.equal(operation, 'cancel');
        return {kind: 'already_satisfied', attemptRef: body.attemptRef,
          cancellation: {kind: 'already_terminal', ref: foreign ? {...ref, runDefinitionCid: 'sha256:' + 'c'.repeat(64)} : ref,
            cancelRef: {...ref, cancelId: body.cancelId, expectedRevision: body.expectedRevision}, revision: 19}};
      }});
      t.after(() => client.close());
      return {run: await client.attach(ref), calls};
    }
    const original = await fixture();
    await check(assert, original.run);
    assert.deepEqual(original.calls, ['attach', 'status', 'cancel', ...(name === 'execution' ? ['status'] : [])]);
    const foreign = await fixture({foreign: true});
    await assert.rejects(check(assert, foreign.run), {code: 'CancellationUnknown'});
    assert.equal(foreign.calls.filter(value => value === 'cancel').length, 1);
    if (name === 'execution') {
      const pending = await fixture({physicalStop: 'unknown'});
      await assert.rejects(check(assert, pending.run), {code: 'ERR_ASSERTION'});
      assert.equal(pending.calls.filter(value => value === 'cancel').length, 1,
        'a terminal cancellation fact cannot replace the separate physical-stop observation');
    }
  }
});

test('packed expired recovery supplies its original unresolved lookup before SDK submission', async t => {
  const {connectInProcess} = await import('../packages/sdk/host-port.mjs') as {connectInProcess: SyncFixtureConnect};
  const {getSubmissionOutcome} = await import('../packages/sdk/index.mjs');
  const {submissionEpoch} = await import('../packages/sdk/submission-fixture.mjs');
  const source = readFileSync(new URL('./test-packed-client-checkpoint.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const writer = tree.body.map(node => ((node as ExpressionStatement).expression as AwaitExpression | undefined)?.argument as CallExpression | undefined).find(node =>
    (node?.callee as Identifier | undefined)?.name === 'writeFile' && (node!.arguments[0] as CallExpression | undefined)?.arguments?.some(value => (value as Literal).value === 'client.mjs'));
  assert(writer);
  assert.equal((writer.arguments[1] as TemplateLiteral).expressions.length, 0);
  const actor = (writer.arguments[1] as TemplateLiteral).quasis[0].value.cooked!;
  const body = parseJavaScript(actor, {ecmaVersion: 'latest', sourceType: 'module'});
  const steps = body.body.flatMap(node => (node as VariableDeclaration).declarations ?? []).find(node => (node.id as Identifier).name === 'steps');
  const method = ((steps!.init as ObjectExpression).properties as Property[]).find(node => (node.key as Identifier).name === 'recoveredAgain')!;
  const recoveredAgain = new Function('as', 'assert', 'requestId', 'text', 'process',
    'return ({' + actor.slice(method.start, method.end) + '}).recoveredAgain;');
  const calls: string[] = [], requestId = 'expired-original', text = '{"original":"historical input"}';
  const ref = {namespaceId: 'packed-recovery', authorityScopeCid: submissionEpoch.authorityScopeCid,
    runDefinitionCid: 'sha256:' + 'd'.repeat(64)};
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {perform(operation, packet) {
    if (operation === 'connect') return {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
      durability: 'durable', scopeRef: 'packed-recovery', capabilities: ['aql-document'], submissionEpoch,
      limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
        maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
    if (operation === 'close') return;
    calls.push(operation);
    if (operation === 'lookup-request') return {kind: 'found', requestId, ref,
      durability: 'durable', lookupExpiresAt: '2099-01-01'};
    if (operation === 'attach') {assert.deepEqual(packet.ref, ref); return {ref, durability: 'durable', revision: 1};}
    if (operation === 'wait') return {version: 'actql-run-state/0.1', run_id: 'expired', revision: 1,
      status: 'failed', updated_at: '2026-10-09T00:00:00.000Z', next_action: {kind: 'none'},
      result_available: false, result_availability: {answer: {state: 'unavailable', reason: 'not_published',
        observed_at: '2026-10-09T00:00:00.000Z'}}};
    assert.equal(operation, 'submit-named-intent');
    return {kind: 'observed', requestName: packet.requestName, intentCid: packet.intentCid,
      attemptRef: packet.attemptRef, outcome: {kind: 'preparation_failed', submissionRef: packet.submissionRef,
        intentCid: packet.intentCid, problem: {code: 'ACTQL_E_DELEGATION_UNAVAILABLE', classification: 'operation_failed'}}};
  }});
  t.after(() => client.close());
  let originalLookup, submittedOptions;
  const owner = {async lookupRequest(id: string) {assert.equal(id, requestId); return originalLookup = await client.lookupRequest(id);},
    attach: (reference: Parameters<typeof client.attach>[0]) => client.attach(reference), startSource(value: Parameters<typeof client.startSource>[0], options: Parameters<typeof client.startSource>[1]) {
      assert.equal(value, text); submittedOptions = options; return client.startSource(value, options);
    }};
  await recoveredAgain(async (token: string) => {assert.equal(token, 'owner-token'); return owner;},
    assert, requestId, text, {env: {EXPECT_STATUS: 'failed'}})();
  assert.equal(submittedOptions!.unresolvedHistory, originalLookup);
  assert.deepEqual(calls, ['lookup-request', 'attach', 'wait'], 'historical recovery never submits another intent');
  await assert.rejects(client.startSource(text, {format: 'json', requestId: 'ordinary-new-name'}), error => {
    assert.equal((error as HookFault).code, 'SubmissionPreparationFailed');
    assert.deepEqual((getSubmissionOutcome(error) as Extract<ReturnType<typeof getSubmissionOutcome>, {kind: 'preparation_failed'}>).problem,
      {code: 'ACTQL_E_DELEGATION_UNAVAILABLE', classification: 'operation_failed'});
    return true;
  });
  assert.equal(calls.filter(value => value === 'submit-named-intent').length, 1,
    'ordinary requestId-only first binding keeps its separate legitimate Host operation');
});

test('computation cleanup keeps shared reservations and cumulative use', async () => {
  const source = await readFile(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const declarations = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body;
  const functions = ['assertReleasedComputationCleanup', 'assertCompletedComputationCleanup']
    .map(name => declarations.find(node => node.type === 'FunctionDeclaration' && (node.id as Identifier).name === name));
  assert.ok(functions.every(Boolean));
  const check = new Function('assert', functions.map(node => source.slice(node!.start, node!.end)).join('\n') +
    '; return assertCompletedComputationCleanup;')(assert);
  const snapshot = (heldBytes: string, transferredBytes: string, planningWork: string) => ({resourceUsage: {
    reservedExecutionBytes: '100', reservedRetentionBytes: '50', reservedTransferBytes: '10',
    heldBytes, transferredBytes, planningWork,
  }});
  const completed = snapshot('40', '3', '7'), pending = snapshot('20', '4', '8');
  const released = snapshot('0', '6', '9');
  check(completed, pending, released);
  for (const key of ['transferredBytes', 'planningWork'] as const) {
    const regressedPending = structuredClone(pending);
    regressedPending.resourceUsage[key] = '0';
    assert.throws(() => check(completed, regressedPending, released));
    const regressedRelease = structuredClone(released);
    regressedRelease.resourceUsage[key] = '0';
    assert.throws(() => check(completed, pending, regressedRelease));
  }
  assert.throws(() => check(completed, pending, snapshot('1', '6', '9')));
  assert.throws(() => check(completed, pending, undefined));
});
import './packed-duckdb-capability-input.test.mjs';
import './historical-typed-values-binding.test.mjs';

import './packed-remote-observation-policy.test.mjs';

import './packed-browser-source-closure.test.mjs';


test('distribution mutation matrix executes each unchanged script once after its original preparation', () => {
  const job = jobs['client-distribution-mutations'];
  const expected = [
    {mutation: 'read-row', script: 'check-read-row-mutations.mjs'},
    {mutation: 'submission-input', script: 'check-submission-input-mutations.mjs'},
    {mutation: 'submission-check-observation', script: 'check-submission-check-observation-mutations.mjs'},
    {mutation: 'effect-uncertainty', script: 'check-effect-uncertainty-mutations.mjs'},
  ];
  assert.deepEqual(job.strategy, {'fail-fast': false, matrix: {include: expected}});
  assert.equal(new Set(expected.map(row => row.script)).size, 4);
  assert.equal(job['continue-on-error'], undefined);
  const tests = job.steps.filter(step => step.name?.startsWith('Test '));
  assert.equal(tests.length, 1);
  assert.equal(tests[0].run, 'node scripts/${{ matrix.script }}');
  assert.equal(tests[0].if, "${{ !cancelled() && steps.distribution-preparation.outcome == 'success' }}");
  assert.equal(tests[0]['continue-on-error'], undefined);
  const local = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts['check:distribution-client'].split(' && ');
  assert.deepEqual(expected.map(({script}) => tests[0].run!.replace('${{ matrix.script }}', script)), local.slice(6, 10));
  assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
  assert(!jobs.client.needs!.includes('client-distribution-mutations'));
  assert.match(job.if!, /github\.event_name != 'pull_request'/u);
});

// These actual Core/SQLite cases use the existing distribution runtime setup.
test('Journal same-parent retention and current custody tests run once in distribution', () => {
  const command = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts['check:distribution-client'];
  const commands = runs('client-distribution');
  for (const path of ['adapters/host-node/client-request-journal-parent-budget.test.mjs',
    'adapters/host-node/client-submission-usage.test.mjs',
    'adapters/host-node/host-journal-schema-support.test.mjs']) {
    assert.equal(command.split(/\s+/).filter((token: string) => token === path).length, 1);
    assert.equal(commands.flatMap(value => value.split(/\s+/)).filter(token => token === path).length, 1);
    for (const consumer of consumers.filter(name => name !== 'client-distribution')) {
      assert.equal(runs(consumer).flatMap(value => value.split(/\s+/)).filter(token => token === path).length, 0);
    }
  }
});
