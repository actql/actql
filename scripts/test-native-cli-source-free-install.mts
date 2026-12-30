// Actual fixed-cohort global installation and source-free Local execution.
// Controlled Model and File approval cases use the same installed Native
// artifact. The consumer loads no repository runtime or Node Host.
import assert from 'node:assert/strict';
import {validWireRunPlanViewShape} from '../packages/client-wire/index.mjs';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {execFile} from 'node:child_process';
import {createHash, randomUUID} from 'node:crypto';
import {createReadStream, type ReadStream} from 'node:fs';
import {lstat, mkdir, readFile, readdir, realpath, writeFile, unlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {createInterface} from 'node:readline';
import {DatabaseSync} from 'node:sqlite';
import {platformKey} from '../packages/native-cli/bin/actql.mjs';
import {parseProjectInitSupport} from '../packages/native-cli/lib/project-scaffold.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {verifyNativeCliRelease} from './native-cli-release.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {admitInstalledLocalRuntime, installedLocalRuntimeEnvironment} from '../packages/native-cli/lib/local-runtime.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {assertNativeCapacityFailedRun, nativeCapacityRunRecords} from './fixtures/native-capacity-failed-run.mjs';
import {nativeFiniteRunPolicyFixture, numericPublicationCapacity, numericResultStore} from './fixtures/native-finite-run-policy.mjs';
import {assertLargeDefaultResult, largeDefaultResultProgram} from './fixtures/large-default-result.mjs';
import {analyticInputQuotaFailure, explicitAnalyticCapacity, fullInputWindow, leftJoinWindowRegressions} from './fixtures/order-window-source-input.mjs';
import {aggregateArrayCapacityFailure, aggregateArrayCapacitySuccess, explicitAggregateArrayCapacity}
  from './fixtures/aggregate-array-capacity.mjs';
import {assertMockInferItemRows, mockInferItemCases, mockInferItemJournal, prepareMockInferItemCase}
  from './fixtures/mock-infer-item-capacity.mjs';
import {assertPublicQueryRows, dateLiteralOriginal, timestampLiteralOriginal,
  generateArrayOriginalCases, farmFingerprintOriginal, sha256Original, toJsonStringOriginal,
  jsonValueOriginals,
  regexpContainsOriginal, arrayLengthOriginal, unixSecondsOriginal,
  commaJoinOriginal} from './fixtures/public-query-input.mjs';
import {captureNativeMockCommand, nativeLauncherEnvelope,
  nativeProjectAcceptanceObservations} from './native-cli-mock-scenario.mjs';
import {checkTerminalMockRows, terminalMockScenario} from '../adapters/host-node/fixtures/mock-project-terminal-public.mjs';
import {observeNativeResourceOperatorShape} from './native-source-free-resource-shape.mjs';
import {observeNativeUnionRows, observeNativeUnionRowPolicy} from './native-cli-union-rows.mjs';
import {sealedResultCases, sealedResultProgram, verifySealedResultIdentity, verifySealedResultRows} from './fixtures/sealed-result-replay.mjs';
import {nativeModelTerminalCases, nativeStandardModelApiModes,
  observeInstalledModel} from './native-cli-model-scenario.mjs';
import {assertRelationEqualityRows, groupedCountCapacityProgram, groupedCountCapacityRows,
  relationCountCapacityProgram, relationEqualityCapacityProgram, relationExecutionByteCapacityProgram}
  from './fixtures/relation-count-capacity.mjs';
import {crossJoinDocument, crossJoinLogicalResultCid, crossJoinRows,
  groupedJoinDocument, groupedJoinLogicalResultCid, groupedJoinRows,
  valuesDeriveDocument, valuesDeriveLogicalResultCid, valuesDeriveRows} from './fixtures/native-workerd-relations.mjs';

type WorkCounter = {tag: number; count: number};
type SourceFreeInput = 'query-text' | 'program';
type NativePhase = {tag: number; name: string; begins: number; ends: number; active: number; unmatched_end: number};
type WorkReceipt = ReturnType<typeof requireNativeSourceFreeWorkCounts> & {pid: number};
type NativeReply = {
  code: number | null; signal: NodeJS.Signals | null; stdout: string; stderr: string; elapsedMs?: number; pid?: number;
  sourceFreeWork?: WorkReceipt;
};
type Cli = (args: readonly string[], cwd: string, expectedCode?: number) => Promise<NativeReply>;
type RootCli = {root: string; cli: Cli};
type ProjectCli = {project: string; cli: Cli};
type WithEnvironment = {environment: NodeJS.ProcessEnv};
type OperatorAssets = Readonly<Record<string, string>> & {'result-policy': string};
type OperatorLibraries = {sqlite: string; crypto: string};
type OperatorMaterials = {project: string; assets: OperatorAssets; libraries: OperatorLibraries; runtimeWire: string};
type OperatorOptions = OperatorMaterials & {
  maxRows: number; journalRecordLimit?: number; includeSqlResult?: boolean; additionalResultNames?: readonly string[];
  maxArtifactRows?: number | null;
  resultPayloadBytes?: number;
  stdoutFormats?: readonly string[];
  capacity?: typeof explicitAnalyticCapacity | typeof explicitAggregateArrayCapacity;
};
type ExpectedNumeric = {name: string; sql: string; rows: readonly unknown[] | undefined; unordered?: boolean; parameters?: boolean};
type ResourceRow = Readonly<Record<string, unknown>>;
type NumericObservation = {
  name: string; checkRunnable: string; rows: ExpectedNumeric['rows']; coldSavedWithoutProgram: boolean;
  savedAfterLaterSubmissions?: boolean;
};
type OriginalRef = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type LogicalPort = {role: string; port_id: string; carrier: string;
  source?: {kind: string; output_port_id: string; step_id: string}};
type LogicalStep = {operator: string; step_id: string; ports: LogicalPort[];
  key: {version: string; compiled_plan_cid: string; self_cid: string; stage_ordinal: number; occurrence: unknown}};
type SavedPlan = {version: string; run_ref: unknown; plan_view: {
  version: string; compiled_plan_cid: string; observation: string; provider_io: number; logical_map: {
    version: string; compiled_plan_cid: string; program_definition_cid: string; self_cid: string; steps: LogicalStep[];
  };
}};
type RecordingMeta = Record<string, unknown> & {overflow: boolean};
type NativeRunState = {version: string; status: string; run_id: string; result_availability: Record<string, unknown>;
  control?: {physical_stop: string}};
type NativeNamedFileReport = {version: string; run: NativeRunState; delivery_status: string;
  deliveries: {delivery_id: string; status: string; request: {result: string; result_cid: string};
    receipt?: {delivered_byte_count: number; delivered_sha256: string; egress_admission_cid: string}; error?: {code: string}}[]};
type NativeCheck = {outcome: string; version: string; report: {verdict: string; runnable: {verdict: string}}};
type NativePlanSummary = {version: string};
type ProcessReport = {header: {glibcVersionRuntime?: string}};
type ConfigurationEnvironment = {evidence_bundle_cid?: string; host_policy_profile: {capacity: object}};
type ChildFailure = {code?: number | string; signal?: NodeJS.Signals | null; killed?: boolean; exitCode?: number | null;
  pid?: number; stdout?: string; stderr?: string};
type ChildResult = {code: number | string | null; signal: NodeJS.Signals | null; stdout: string; stderr: string; killed?: boolean};
type AttemptRecord = {
  sourceFreeWork?: never;
  phase: string; args: readonly string[]; pid?: number; code?: number | null;
  signal?: string | null; stdout?: string; stderr?: string;
};
type InstalledRecord = ChildResult & {command: string; args: readonly string[]; cwd: string; elapsedMs: number;
  sourceFreeWork?: WorkReceipt; pid?: number};
type RecordedCommand = InstalledRecord | AttemptRecord;
type ModelSelection = {requireModelTerminal: boolean; requireDependentModel: boolean};
type OriginalArtifact = Awaited<ReturnType<typeof verifyNativeCliRelease>>['artifacts'][number];
type CleanupConsumer = {
  command: string; args: readonly string[]; observationPath: string; receiptPath: string; failurePath: string;
  expected: Readonly<Record<string, unknown>>; env?: NodeJS.ProcessEnv; timeout?: number;
};
type ProvisionalObservation = Record<string, unknown> & {status: string; registryClosed: boolean; consumer: string; records?: unknown};
type JournalObservation = {
  limit: number; acceptedSubmissions: number; failedFreshSubmissionAttempts: number;
  refusal: ReturnType<typeof requireNativeJournalCapacityRefusal>; allOriginalSavedAfterRefusal?: boolean;
};

const repository = fileURLToPath(new URL('../', import.meta.url));

// Existing process counters measure these actual call sites, not SQL compiler
// internals. In particular tag 17 counts a legacy JSON/submitted-intent helper;
// zero there does not establish zero SQL parse, check or compilation work.
export function requireNativeSourceFreeWorkCounts(operation: string, counters: readonly WorkCounter[],
    input: SourceFreeInput = 'query-text') {
  assert(['check', 'run', 'sql', 'result'].includes(operation));
  assert(input === 'query-text' || operation === 'check' || operation === 'run');
  const selected = (tag: number) => {
    const rows = counters.filter(row => row.tag === tag);
    assert.equal(rows.length, 1, `Missing or duplicate Native work counter ${tag}`);
    assert(Number.isSafeInteger(rows[0].count) && rows[0].count >= 0);
    return rows[0].count;
  };
  const measured = {
    checkingEnvironmentAdmissions: selected(21),
    runInstallationAdmissions: selected(31),
    packagedRuntimeOriginalChecks: selected(59),
    legacyJsonOrSubmittedIntentHelperCalls: selected(17),
    requestQueryParseCalls: selected(66),
    requestQueryLowerCalls: selected(67),
    requestSemanticCheckCalls: selected(68),
    requestProgramCompileCalls: selected(69),
  };
  assert.equal(measured.checkingEnvironmentAdmissions, operation === 'result' ? 0 : 1,
    'Repeated or missing checking Environment admission');
  for (const name of ['runInstallationAdmissions',
    'packagedRuntimeOriginalChecks'] as const) assert.equal(measured[name], 1, `Repeated or missing ${name}`);
  // A structured Program still requires a check and compilation. Only query
  // text has a query parse and lower step.
  const expectedQueryCalls = operation === 'result' || input === 'program' ? 0 : 1;
  for (const name of ['requestQueryParseCalls', 'requestQueryLowerCalls'] as const)
    assert.equal(measured[name], expectedQueryCalls, `Repeated or missing ${name}`);
  assert.equal(measured.requestSemanticCheckCalls, operation === 'result' ? 0 : 1,
    'Repeated or missing requestSemanticCheckCalls');
  assert.equal(measured.requestProgramCompileCalls, operation === 'run' || operation === 'sql' ? 1 : 0,
    'Repeated or missing requestProgramCompileCalls');
  return {operation, measured, unmeasured: {
    otherCheckerPhaseCalls: null, immutableBodyReadmissionCalls: null,
  }};
}

export async function observeNativeSourceFreeCommand({args, cwd, cli, environment, input = 'query-text'}:
    WithEnvironment & {args: readonly string[]; cwd: string; cli: Cli; input?: SourceFreeInput}) {
  assert(['check', 'run', 'sql', 'result'].includes(args[0]));
  const flags = ['ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS'];
  const previous = flags.map(key => [key, environment[key]] as const);
  let record;
  try {
    for (const key of flags) environment[key] = '1';
    record = await cli(args, cwd);
  } finally {
    for (const [key, value] of previous) {
      if (value === undefined) delete environment[key];
      else environment[key] = value;
    }
  }
  assert.equal(record.code, 0); assert.equal(record.signal, null);
  const envelope = nativeLauncherEnvelope(record.stderr, 'required');
  const groups = nativeProjectAcceptanceObservations(envelope.native);
  assert.equal(groups.length, 1, 'One original Native process required');
  assert.equal(groups[0].events.length, 0, 'Source-free command repeated Model or Effect work');
  // The existing parser owns the complete schema and tag inventory. Inspect
  // only recording integrity and the selected existing counters afterward.
  const rows = envelope.native.trimEnd().split('\n').map(line => {
    const space = line.indexOf(' ');
    return {marker: line.slice(0, space), value: JSON.parse(line.slice(space + 1)) as unknown};
  });
  const selectedMeta = rows.find(row => row.marker === 'ACTQL_NATIVE_TIMINGS');
  const meta = selectedMeta!.value as RecordingMeta;
  for (const key of ['initializing_drops', 'invalid_tags', 'invalid_amounts', 'clock_failures',
    'stack_overflows']) assert.equal(meta[key], 0, `Incomplete Native counter recording: ${key}`);
  assert.equal(meta.overflow, false, 'Overflowed Native work counters');
  record.sourceFreeWork = {pid: groups[0].pid,
    ...requireNativeSourceFreeWorkCounts(args[0], rows.filter(row => row.marker === 'ACTQL_NATIVE_COUNTER')
      .map(row => row.value as WorkCounter), input)};
  return record;
}

// Each fresh project has one original Run and two independently opened deliveries.
export async function observeNativeDefaultTables({root, cli}: RootCli) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const sevens = (count: number) => '[' + Array<string>(count).fill('7').join(',') + ']';
  const cases = [
    {query: 'SELECT 42 AS n', table: 'n\n--\n42\n', jsonl: '{"n":42}\n'},
    {query: 'SELECT 42 AS n WHERE FALSE', table: 'n\n-\n', jsonl: ''},
    {query: 'SELECT a AS n FROM UNNEST(' + sevens(11) + ') AS a CROSS JOIN UNNEST(' + sevens(91) + ') AS b',
      table: 'n\n-\n' + '7\n'.repeat(1001), jsonl: '{"n":7}\n'.repeat(1001)},
  ];
  for (const operation of ['sql', 'aql']) {
    for (const [index, {query, table, jsonl}] of cases.entries()) {
      const project = join(root, 'default-table-' + operation + '-' + index);
      await cli(['init', '--template', 'source-free', project], root);
      const first = await cli([operation, query], project);
      assert.equal(first.code, 0);
      assert.equal(first.stdout, table);
      assert.doesNotMatch(first.stderr, /ACTQL_E_CLEANUP_PENDING/u);
      const path = join(project, '.actql', stateDirectory, journalDatabaseFile);
      const original = nativeCapacityRunRecords(path);
      const runs = original.filter(row => row.namespace === 'client_runs');
      assert.equal(runs.length, 1);
      const saved = JSON.parse(Buffer.from(String(runs[0]!.body), 'hex').toString('utf8')) as {run_definition: string};
      const {run_id: id} = JSON.parse(saved.run_definition) as {run_id: string};
      const cold = await cli(['result', id, '--format', 'jsonl'], project);
      assert.notEqual(first.pid, cold.pid);
      assert.equal(cold.code, 0);
      assert.equal(cold.stdout, jsonl);
      assert.doesNotMatch(cold.stderr, /ACTQL_E_CLEANUP_PENDING/u);
      assert.deepEqual(nativeCapacityRunRecords(path), original);
      const journal = new DatabaseSync(path, {readOnly: true});
      try {
        const deliveries = journal.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'delivery_record_head'").all();
        assert.equal(deliveries.length, 2);
        for (const {body} of deliveries) {
          const receipt = JSON.parse(String(body));
          assert.equal(receipt.state, 'succeeded');
          assert.deepEqual(receipt.cleanup_owner_cids, []);
          assert.equal(receipt.confirmed_byte_count, Buffer.byteLength(jsonl));
          assert.equal(receipt.delivered_sha256, createHash('sha256').update(jsonl).digest('hex'));
        }
      } finally {
        journal.close();
      }
    }
  }
}

export async function observeNativeNamedResults({root, cli}: RootCli) {
  const project = join(root, 'named-results');
  await cli(['init', '--template', 'source-free', project], root);
  const file = 'named-results.aql';
  const input = join(project, file);
  const fixture = await readFile(new URL('./fixtures/named-result-publication.json', import.meta.url), 'utf8');
  const {aql, results} = JSON.parse(fixture) as {aql: string; results: Record<string, readonly unknown[]>};
  await writeFile(input, aql, {flag: 'wx', mode: 0o600});
  const run = await cli(['run', file, '--json'], project);
  const state = JSON.parse(run.stdout) as NativeRunState;
  assert.equal(state.version, 'actql-run-state/0.1');
  assert.equal(state.status, 'succeeded');
  assert.equal(typeof state.run_id, 'string');
  assert(state.run_id.length > 0);
  const names = Object.keys(results).sort();
  assert.deepEqual(Object.keys(state.result_availability).sort(), names);
  const absent = await cli(['result', state.run_id, '--result', 'undeclared', '--format', 'jsonl'], project, 1);
  assert.equal(absent.stdout, '');
  assert.match(absent.stderr, /^actql-native-client: LocalResultNotDeclared\b/u);
  const foreignProject = join(root, 'foreign-named-results');
  await cli(['init', '--template', 'source-free', foreignProject], root);
  const foreign = await cli(['result', state.run_id, '--result', names[0], '--format', 'jsonl'],
    foreignProject, 1);
  assert.equal(foreign.stdout, '');
  assert.match(foreign.stderr, /\bLocalOriginalRunStateUnavailable\b/u);
  const foreignAbsent = await cli(['result', state.run_id, '--result', 'undeclared', '--format', 'jsonl'],
    foreignProject, 1);
  assert.equal(foreignAbsent.stdout, '');
  assert.equal(foreignAbsent.stderr, foreign.stderr);
  const pids = new Set([run.sourceFreeWork!.pid]);
  const readResults = async () => {
    for (const [name, expected] of Object.entries(results)) {
      const saved = await cli(['result', state.run_id, '--result', name, '--format', 'jsonl'], project);
      assert(!pids.has(saved.sourceFreeWork!.pid), 'Use a fresh Native process for each Result read');
      pids.add(saved.sourceFreeWork!.pid);
      assert.deepEqual(saved.stdout.trimEnd().split('\n').map(line => JSON.parse(line) as unknown), expected);
    }
  };
  await readResults();
  await unlink(input);
  const saved = JSON.parse((await cli(['status', state.run_id, '--json'], project)).stdout) as NativeRunState;
  assert.equal(saved.run_id, state.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(Object.keys(saved.result_availability).sort(), names);
  await readResults();
  const fileName = 'saved-before-change.jsonl';
  const receiptName = 'saved-before-change.receipt.json';
  const deliveryArgs = ['result', state.run_id, '--result', 'before_change', '--format', 'jsonl',
    '--output', fileName, '--json'];
  const delivered = await cli([...deliveryArgs, '--receipt', receiptName], project);
  assert(!pids.has(delivered.sourceFreeWork!.pid), 'Use a fresh Native process for the Saved File delivery');
  pids.add(delivered.sourceFreeWork!.pid);
  const report = JSON.parse(delivered.stdout) as NativeNamedFileReport;
  assert.equal(report.version, 'actql-cli-run-response/0.1');
  assert.equal(report.run.run_id, state.run_id);
  assert.equal(report.delivery_status, 'delivered');
  assert.equal(report.deliveries.length, 1);
  const entry = report.deliveries[0];
  assert.equal(entry.status, 'delivered');
  assert.equal(entry.request.result, 'before_change');
  assert.match(entry.request.result_cid, /^sha256:[0-9a-f]{64}$/u);
  const savedFile = await readFile(join(project, fileName), 'utf8');
  assert.deepEqual(savedFile.trimEnd().split('\n').map(line => JSON.parse(line) as unknown), results.before_change);
  const receipt = JSON.parse(await readFile(join(project, receiptName), 'utf8'));
  assert.deepEqual(entry.receipt, receipt);
  assert.equal(entry.receipt?.delivered_byte_count, Buffer.byteLength(savedFile));
  assert.equal(entry.receipt?.delivered_sha256, createHash('sha256').update(savedFile).digest('hex'));
  const altered = savedFile.replace('3', '9');
  assert.notEqual(altered, savedFile);
  await writeFile(join(project, fileName), altered);
  const unconfirmedName = 'unconfirmed.receipt.json';
  const refused = await cli([...deliveryArgs, '--receipt', unconfirmedName], project, 1);
  const pending = JSON.parse(refused.stdout) as NativeNamedFileReport;
  assert.equal(pending.run.run_id, state.run_id);
  assert.equal(pending.delivery_status, 'pending');
  assert.equal(pending.deliveries.length, 1);
  const unconfirmed = pending.deliveries[0];
  assert.equal(unconfirmed.status, 'pending');
  assert.equal(unconfirmed.error?.code, 'LocalResultDeliveryUnconfirmed');
  assert.equal(unconfirmed.delivery_id, entry.delivery_id);
  assert.deepEqual(unconfirmed.request, entry.request);
  assert.equal(unconfirmed.receipt, undefined);
  await assert.rejects(readFile(join(project, unconfirmedName)), {code: 'ENOENT'});
  assert.equal(await readFile(join(project, fileName), 'utf8'), altered);
  return {runId: state.run_id, results, submissionCalls: 1, nativeRunAndResultProcesses: pids.size,
    coldNamedFileDelivered: true,
    fixtureSha256: createHash('sha256').update(fixture).digest('hex'),
    undeclaredResultRefused: true, foreignRunRefused: true, coldSavedWithoutProgram: true};
}

export async function observeNativeSavedFileGroup({project, cli, runId, results}: ProjectCli & {
  runId: string; results: Record<string, readonly unknown[]>;
}) {
  const names = ['before_change', 'after_change'];
  const files = names.map(name => 'group-' + name + '.jsonl');
  const args = ['result', runId, ...names.flatMap((name, index) => ['--deliver', name + '=jsonl:' + files[index]]), '--json'];
  const receiptPath = 'group.receipts.json';
  const delivered = JSON.parse((await cli([...args, '--receipt', receiptPath], project)).stdout) as NativeNamedFileReport;
  assert.equal(delivered.run.run_id, runId);
  assert.equal(delivered.delivery_status, 'delivered');
  assert.deepEqual(delivered.deliveries.map(entry => [entry.request.result, entry.status]), names.map(name => [name, 'delivered']));
  const receipts = JSON.parse(await readFile(join(project, receiptPath), 'utf8')) as unknown[];
  assert.deepEqual(receipts, delivered.deliveries.map(entry => entry.receipt));
  const output = await Promise.all(files.map(file => readFile(join(project, file), 'utf8')));
  for (const [index, body] of output.entries()) {
    assert.deepEqual(body.trimEnd().split('\n').map(line => JSON.parse(line) as unknown), results[names[index]]);
    assert.equal(delivered.deliveries[index].receipt?.delivered_byte_count, Buffer.byteLength(body));
    assert.equal(delivered.deliveries[index].receipt?.delivered_sha256, createHash('sha256').update(body).digest('hex'));
  }
  const firstPath = join(project, files[0]);
  const before = await lstat(firstPath, {bigint: true});
  const secondPath = join(project, files[1]);
  const altered = output[1].replace('7', '9');
  assert.notEqual(altered, output[1]);
  await writeFile(secondPath, altered);
  const partialPath = 'group-partial.receipts.json';
  const partial = JSON.parse((await cli([...args, '--receipt', partialPath], project, 1)).stdout) as NativeNamedFileReport;
  assert.equal(partial.run.run_id, runId);
  assert.equal(partial.delivery_status, 'pending');
  assert.deepEqual(partial.deliveries.map(entry => entry.status), ['delivered', 'pending']);
  assert.deepEqual(partial.deliveries[0], delivered.deliveries[0]);
  assert.equal(partial.deliveries[1].delivery_id, delivered.deliveries[1].delivery_id);
  assert.deepEqual(partial.deliveries[1].request, delivered.deliveries[1].request);
  assert.equal(partial.deliveries[1].error?.code, 'LocalResultDeliveryUnconfirmed');
  assert.equal(partial.deliveries[1].receipt, undefined);
  assert.deepEqual(JSON.parse(await readFile(join(project, partialPath), 'utf8')), [receipts[0]]);
  const after = await lstat(firstPath, {bigint: true});
  assert.equal(after.ino, before.ino);
  assert.equal(after.mtimeNs, before.mtimeNs);
  assert.equal(await readFile(secondPath, 'utf8'), altered);
}

export async function observeNativeRunAndQueryFileOutputs({root, cli}: RootCli) {
  const project = join(root, 'run-file-presentation');
  await cli(['init', '--template', 'source-free', project], root);
  const input = 'named-results.aql';
  const {aql, results, logicalResultCids} =
    JSON.parse(await readFile(new URL('./fixtures/named-result-publication.json', import.meta.url), 'utf8')) as
      {aql: string; results: Record<string, readonly unknown[]>; logicalResultCids: Record<string, string>};
  await writeFile(join(project, input), aql, {flag: 'wx', mode: 0o600});
  const submission = 'submission.json';
  const issued = await cli(['new-submission', '--request-id', 'source-free-file-presentation'], project);
  await writeFile(join(project, submission), issued.stdout, {flag: 'wx', mode: 0o600});
  const names = Object.keys(results);
  const args = ['run', input, '--json', '--submission-ref-file', submission, '--operation-attempt-id', 'file-presentation',
    ...names.flatMap(name => ['--deliver', name + '=jsonl:' + name + '.jsonl'])];
  const fresh = JSON.parse((await cli([...args, '--receipt', 'run.receipt.json'], project)).stdout) as NativeNamedFileReport;
  assert.equal(fresh.run.status, 'succeeded');
  assert.equal(fresh.delivery_status, 'delivered');
  assert.deepEqual(fresh.deliveries.map(entry => [entry.request.result, entry.status]), names.map(name => [name, 'delivered']));
  const runReceipt = JSON.parse(await readFile(join(project, 'run.receipt.json'), 'utf8'));
  assert.equal(runReceipt.version, 'actql-run-receipt/0.1');
  assert.deepEqual(Object.fromEntries(fresh.deliveries.map(({request}) => {
    const artifact = runReceipt.result_artifacts[request.result];
    assert.equal(artifact.result_artifact_cid, request.result_cid);
    return [request.result, artifact.logical_result_cid];
  })), logicalResultCids);
  const paths = names.map(name => join(project, name + '.jsonl'));
  const before = await Promise.all(paths.map(path => lstat(path, {bigint: true})));
  const retainedReceipt = 'retained-run.receipt.json';
  const retained = JSON.parse((await cli([...args, '--receipt', retainedReceipt], project)).stdout) as NativeNamedFileReport;
  assert.equal(retained.run.run_id, fresh.run.run_id);
  assert.deepEqual(retained.deliveries, fresh.deliveries);
  assert.deepEqual(await readFile(join(project, retainedReceipt)), await readFile(join(project, 'run.receipt.json')));
  console.log('Native source-free progress: retained Run receipt verified');
  const human = await cli(args.filter(argument => argument !== '--json'), project);
  assert.deepEqual(human.stdout.split('\n').slice(0, 2),
    [`Run: ${JSON.stringify(fresh.run.run_id)}`, 'State: "succeeded"']);
  console.log('Native source-free progress: human Run file delivery verified');
  const undeclared = await cli([
    'run', input, '--json', '--submission-ref-file', submission, '--operation-attempt-id', 'file-presentation',
    '--deliver', `${names[0]}=jsonl:unwritten.jsonl`, '--deliver', 'undeclared=jsonl:undeclared.jsonl',
    '--receipt', 'undeclared.receipt.json',
  ], project, 1);
  assert.equal(undeclared.stdout, '');
  assert.match(undeclared.stderr, /\bLocalResultNotDeclared\b/u);
  for (const path of ['unwritten.jsonl', 'undeclared.jsonl']) {
    await assert.rejects(lstat(join(project, path)), {code: 'ENOENT'});
  }
  assert.deepEqual(await readFile(join(project, 'undeclared.receipt.json')), await readFile(join(project, 'run.receipt.json')));
  for (const [index, path] of paths.entries()) {
    const after = await lstat(path, {bigint: true});
    assert.equal(after.ino, before[index].ino);
    assert.equal(after.mtimeNs, before[index].mtimeNs);
    const body = await readFile(path, 'utf8');
    assert.deepEqual(body.trimEnd().split('\n').map(row => JSON.parse(row) as unknown), results[names[index]]);
  }

  const output = 'retained-result.jsonl', receipt = 'result.receipt.json';
  const fileArgs = ['result', fresh.run.run_id, '--result', names[0]!, '--format', 'jsonl', '--output', output];
  await cli([...fileArgs, '--receipt', receipt], project);
  const body = await readFile(join(project, output));
  const outputStat = await lstat(join(project, output), {bigint: true});
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, '.actql', stateDirectory, journalDatabaseFile));
  try {
    const namespace = 'client_local_read_evidence';
    const reservations = database.prepare('SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity WHERE namespace = ?').all(namespace);
    assert.equal(reservations.length, 1);
    const {reservation_key: key, reserved_bytes: bytes, reserved_objects: objects} = reservations[0]!;
    assert.equal(typeof key, 'string');
    const evidence = database.prepare(
      'SELECT record_key, revision, body FROM actql_records WHERE namespace = ? ORDER BY record_key');
    const originals = evidence.all(namespace);
    const fileReceipt = JSON.parse(await readFile(join(project, receipt), 'utf8')) as {egress_admission_cid: string};
    const admissions = [...fresh.deliveries.map(entry => entry.receipt!.egress_admission_cid), fileReceipt.egress_admission_cid];
    const saved: string[] = [];
    let measured = 0;
    for (const row of originals) {
      assert.equal(row.revision, 0);
      assert(row.body instanceof Uint8Array);
      const packet = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.equal(JSON.parse(packet.request).logical_request_scope_cid, key);
      saved.push('sha256:' + createHash('sha256').update(packet.egress_admission).digest('hex'));
      measured += row.body.byteLength;
    }
    assert.deepEqual(saved.sort(), admissions.sort());
    assert.equal(bytes, measured);
    // Each admission retains its exact packet bytes, without taking a payload slot.
    assert.equal(originals.length, names.length + 1);
    assert.ok(measured > 0);
    assert.equal(objects, 0);
    assert.equal(database.prepare('DELETE FROM actql_capacity WHERE namespace = ? AND reservation_key = ?').run(namespace, key).changes, 1);
    try {
      const refusedReceipt = 'refused-result.receipt.json';
      const refused = await cli([...fileArgs, '--receipt', refusedReceipt], project, 1);
      assert.equal(refused.stdout, '');
      assert.match(refused.stderr, /\bLocalReadStartRefused\b/u);
      assert.deepEqual(evidence.all(namespace), originals);
      assert.deepEqual(database.prepare('SELECT reservation_key FROM actql_capacity WHERE namespace = ?').all(namespace), []);
      await assert.rejects(lstat(join(project, refusedReceipt)), {code: 'ENOENT'});
      assert.deepEqual(await readFile(join(project, output)), body);
      const unchanged = await lstat(join(project, output), {bigint: true});
      assert.equal(unchanged.ino, outputStat.ino);
      assert.equal(unchanged.mtimeNs, outputStat.mtimeNs);
    } finally {
      assert.equal(database.prepare('INSERT INTO actql_capacity VALUES (?, ?, ?, ?)').run(namespace, key, bytes, objects).changes, 1);
    }
  } finally { database.close(); }
  const restoredReceipt = 'restored-result.receipt.json';
  await cli([...fileArgs, '--receipt', restoredReceipt], project);
  assert.deepEqual(await readFile(join(project, restoredReceipt)), await readFile(join(project, receipt)));
  console.log('Native source-free progress: retained Result receipt requires its original reservation');

  for (const operation of ['sql', 'aql']) {
    const output = operation + '.jsonl';
    const result = await cli([operation, 'SELECT 247 AS n', '--format', 'jsonl', '--output', output], project);
    assert.equal(result.stdout, '');
    assert.deepEqual(JSON.parse(await readFile(join(project, output), 'utf8')), {n: 247});
  }
}

async function observeNativeWorkerdRelation({root, cli}: RootCli, name: string,
  document: string, expectedRows: readonly object[], logicalResultCid: string) {
  const project = join(root, `native-workerd-${name}`);
  await cli(['init', project], root);
  const input = 'program.json';
  await writeFile(join(project, input), document, {flag: 'wx', mode: 0o600});
  const report = JSON.parse((await cli(['run', input, '--format', 'json', '--json',
    '--deliver', 'answer=jsonl:answer.jsonl', '--receipt', 'receipt.json'], project)).stdout) as NativeNamedFileReport;
  assert.equal(report.run.status, 'succeeded');
  assert.equal(report.delivery_status, 'delivered');
  assert.deepEqual(report.deliveries.map(entry => [entry.request.result, entry.status]), [['answer', 'delivered']]);
  const receipt = JSON.parse(await readFile(join(project, 'receipt.json'), 'utf8'));
  assert.equal(receipt.version, 'actql-run-receipt/0.1');
  assert.equal(receipt.result_artifacts.answer.result_artifact_cid, report.deliveries[0]!.request.result_cid);
  assert.equal(receipt.result_artifacts.answer.logical_result_cid, logicalResultCid);
  const jsonl = await readFile(join(project, 'answer.jsonl'), 'utf8');
  assert.deepEqual(jsonl.trimEnd().split('\n').map(line => JSON.parse(line) as unknown), expectedRows);
}

// Independent scalar, aggregate and window expectations under the ordinary
// init profile.
export const nativeDefaultNumericQueries: readonly ExpectedNumeric[] = Object.freeze([
  {name: 'sum', sql: 'WITH x AS (SELECT 1 AS n UNION ALL SELECT 2 AS n) SELECT SUM(n) AS total FROM x', rows: [{total: 3}]},
  {name: 'average', sql: 'WITH x AS (SELECT 1 AS n UNION ALL SELECT 2 AS n) SELECT AVG(n) AS total FROM x', rows: [{total: 1.5}]},
  {name: 'decimal', sql: "WITH x AS (SELECT CAST('1.25' AS DECIMAL(8,2)) AS n UNION ALL SELECT CAST('2.75' AS DECIMAL(8,2)) AS n) SELECT SUM(n) AS total FROM x", rows: [{total: '4.00'}]},
  {name: 'controls', sql: 'WITH x AS (SELECT 1 AS n UNION ALL SELECT 2 AS n) SELECT COUNT(*) AS count, MIN(n) AS minimum FROM x', rows: [{count: 2, minimum: 1}]},
  {name: 'where', sql: 'WITH x AS (SELECT 1 AS n UNION ALL SELECT 2 AS n) SELECT n FROM x WHERE n > 1', rows: [{n: 2}]},
  {name: 'grouped', sql: "WITH x AS (SELECT 'a' AS bucket, 1 AS n UNION ALL SELECT 'a' AS bucket, 2 AS n UNION ALL SELECT 'b' AS bucket, 4 AS n) SELECT bucket, SUM(n) AS total, AVG(n) AS average FROM x GROUP BY bucket ORDER BY bucket", rows: [{bucket: 'a', total: 3, average: 1.5}, {bucket: 'b', total: 4, average: 4}]},
  {name: 'empty', sql: 'WITH x AS (SELECT 1 AS n WHERE FALSE) SELECT SUM(n) AS total, AVG(n) AS average, COUNT(n) AS count FROM x', rows: [{total: null, average: null, count: 0}]},
  {name: 'nulls', sql: 'WITH x AS (SELECT CAST(NULL AS NUMBER) AS n UNION ALL SELECT CAST(NULL AS NUMBER) AS n) SELECT SUM(n) AS total, AVG(n) AS average, COUNT(n) AS count FROM x', rows: [{total: null, average: null, count: 0}]},
  {name: 'mixed-null', sql: 'WITH x AS (SELECT 1 AS n UNION ALL SELECT CAST(NULL AS NUMBER) AS n UNION ALL SELECT 2 AS n) SELECT SUM(n) AS total, AVG(n) AS average FROM x', rows: [{total: 3, average: 1.5}]},
  {name: 'parameters', sql: 'WITH x AS (SELECT @first AS n UNION ALL SELECT @second AS n) SELECT SUM(n) AS total, AVG(n) AS average FROM x', rows: [{total: 3, average: 1.5}], parameters: true},
  {name: 'window-sum', sql: 'WITH x AS (SELECT 2 AS id, 5 AS n UNION ALL SELECT 1 AS id, 3 AS n) SELECT id, SUM(n) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS total FROM x ORDER BY id', rows: [{id: 1, total: 3}, {id: 2, total: 8}]},
  {name: 'window-row-number', sql: 'WITH x AS (SELECT 2 AS id UNION ALL SELECT 1 AS id) SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS ordinal FROM x ORDER BY id', rows: [{id: 1, ordinal: 1}, {id: 2, ordinal: 2}]},
  {name: 'window-typed-null', sql: 'WITH x AS (SELECT 3 AS id, 5 AS n UNION ALL SELECT 1 AS id, CAST(NULL AS NUMBER) AS n UNION ALL SELECT 2 AS id, 3 AS n) SELECT id, SUM(n) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS total FROM x ORDER BY id', rows: [{id: 1, total: null}, {id: 2, total: 3}, {id: 3, total: 8}]},
  ...[...leftJoinWindowRegressions, fullInputWindow].map(({name, text, expected}) => ({name, sql: text, rows: expected})),
  {name: dateLiteralOriginal.name, sql: dateLiteralOriginal.text, rows: dateLiteralOriginal.expected},
  {name: timestampLiteralOriginal.name, sql: timestampLiteralOriginal.text, rows: timestampLiteralOriginal.expected},
  ...generateArrayOriginalCases.map(({name, text, results}) =>
    ({name, sql: text, rows: results!.main.rows, unordered: results!.main.unordered})),
  {name: farmFingerprintOriginal.name, sql: farmFingerprintOriginal.text,
    rows: farmFingerprintOriginal.expected},
  {name: sha256Original.name, sql: sha256Original.text, rows: sha256Original.expected},
  {name: toJsonStringOriginal.name, sql: toJsonStringOriginal.text,
    rows: toJsonStringOriginal.expected},
  ...jsonValueOriginals.map(({name, text, expected}) => ({name, sql: text, rows: expected})),
  {name: regexpContainsOriginal.name, sql: regexpContainsOriginal.text,
    rows: regexpContainsOriginal.expected},
  ...[arrayLengthOriginal, unixSecondsOriginal, commaJoinOriginal]
    .map(({name, text, expected}) => ({name, sql: text, rows: expected})),
]);

export async function observeNativeDefaultNumericQueries({project, cli, queries = nativeDefaultNumericQueries}:
  ProjectCli & {queries?: readonly ExpectedNumeric[]}) {
  assert(queries.length > 0 && queries.every(entry => nativeDefaultNumericQueries.includes(entry)));
  const cases = join(project, 'numeric-cases');
  await mkdir(cases, {mode: 0o700});
  const rows = (text: string) => text.trim().split('\n').filter(Boolean).map(line => JSON.parse(line) as unknown);
  const assertRows = (actual: readonly unknown[], entry: ExpectedNumeric) => assertPublicQueryRows(actual, entry.rows, entry.unordered);
  const observations: NumericObservation[] = [];
  const retained: {runId: string; entry: ExpectedNumeric}[] = [];
  const currentProject = join(cases, 'ordinary');
  // Repeated admitted intents share one ordinary installation and its finite
  // Journal policy. A fresh Host per query would conceal cumulative refusal.
  await cli(['init', '--template', 'source-free', currentProject], project);
  for (const entry of queries) {
    const file = `numeric-${entry.name}.sql`;
    await writeFile(join(currentProject, file), entry.sql, {flag: 'wx', mode: 0o600});
    const parameters = entry.parameters ? ['--parameter-declarations-file', 'numeric-declarations.json',
      '--parameters-file', 'numeric-parameters.json'] : [];
    if (entry.parameters) {
      await writeFile(join(currentProject, 'numeric-declarations.json'), JSON.stringify({first: {type: 'number'}, second: {type: 'number'}}), {flag: 'wx'});
      await writeFile(join(currentProject, 'numeric-parameters.json'), '{"first":1,"second":2}', {flag: 'wx'});
    }
    const checked = JSON.parse((await cli(['check', file, '--format', 'sql', '--json', ...parameters], currentProject)).stdout) as NativeCheck;
    assert.equal(checked.outcome, 'completed', `${entry.name}: completed check required`);
    assert.equal(checked.report.verdict, 'verified', `${entry.name}: verified check required`);
    assert.equal(checked.report.runnable.verdict, 'yes', `${entry.name}: runnable check required`);
    const state = JSON.parse((await cli(['run', file, '--format', 'sql', '--json', ...parameters], currentProject)).stdout) as NativeRunState;
    assert.equal(state.version, 'actql-run-state/0.1'); assert.equal(state.status, 'succeeded');
    assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
    assert(!retained.some(value => value.runId === state.run_id), 'Fresh submissions must have distinct original Runs');
    assertRows(rows((await cli(['result', state.run_id, '--format', 'jsonl'], currentProject)).stdout), entry);
    // Every cli invocation is a separate process. Removing original inputs
    // makes a new prepare or reexecution unable to replace the saved Result.
    await unlink(join(currentProject, file));
    if (entry.parameters) {
      await unlink(join(currentProject, 'numeric-declarations.json'));
      await unlink(join(currentProject, 'numeric-parameters.json'));
    }
    assertRows(rows((await cli(['result', state.run_id, '--format', 'jsonl'], currentProject)).stdout), entry);
    retained.push({runId: state.run_id, entry});
    observations.push({name: entry.name, checkRunnable: 'yes', rows: entry.rows, coldSavedWithoutProgram: true});
  }
  for (const [invalid, sql] of [['numeric-invalid.sql', "SELECT SUM('not a number') AS total"],
    ['numeric-invalid-syntax.sql', 'SELECT )']]) {
    await writeFile(join(currentProject, invalid), sql, {flag: 'wx'});
    const refusal = JSON.parse((await cli(['check', invalid, '--format', 'sql', '--json'], currentProject, 1)).stdout) as NativeCheck;
    assert.equal(refusal.report.verdict, 'invalid'); assert.equal(refusal.report.runnable.verdict, 'no');
    await unlink(join(currentProject, invalid));
  }
  assert.deepEqual(rows((await cli(['sql', nativeDefaultNumericQueries[0].sql, '--format', 'jsonl'], currentProject)).stdout), [{total: 3}]);
  // Later successful submissions and rejected checks must not evict the oldest
  // originals. These are Saved reads, never another run/sql or hidden Host.
  for (const {runId, entry} of retained) {
    assertRows(rows((await cli(['result', runId, '--format', 'jsonl'], currentProject)).stdout), entry);
    const original = observations.find(value => value.name === entry.name);
    assert(original);
    original.savedAfterLaterSubmissions = true;
  }
  return observations;
}

// Exercise the former 64 KiB Plan boundary with the ordinary init profile.
// Public explain bytes do not measure the separately stored Run metadata row.
export const nativeDefaultUnionCases = Object.freeze([
  {branches: 11, total: 55}, {branches: 17, total: 136}, {branches: 24, total: 276},
]);

// The independent WITH-set golden emits values/derive/select for each
// literal SELECT, N-1 UNION ALL appends, then SUM group/final projection.
// Assert those original logical occurrences and their complete input/output
// connections, rather than accepting any nonempty JSON as a retained Plan.
function assertNativeUnionPlan(value: SavedPlan, originalRef: OriginalRef, branches: number) {
  assert.equal(value.version, 'actql-run-plan-view/0.1');
  assert.deepEqual(value.run_ref, originalRef, 'Saved explain must select the original Run reference');
  const plan = value.plan_view;
  assert.equal(plan?.version, 'actql-plan-view/0.1', 'Complete retained Plan required');
  const cid = /^sha256:[0-9a-f]{64}$/u;
  assert.match(plan.compiled_plan_cid, cid);
  assert.equal(plan.observation, 'static');
  assert.equal(plan.provider_io, 0);
  const map = plan.logical_map;
  assert.equal(map?.version, 'actql-logical-map/0.1');
  assert.equal(map.compiled_plan_cid, plan.compiled_plan_cid);
  assert.match(map.program_definition_cid, cid);
  assert.match(map.self_cid, cid);
  const originalSteps = map.steps;
  assert(Array.isArray(map.steps) && map.steps.length > 0, 'Complete logical steps required');
  const counts = new Map<string, number>(), outputs = new Map<string, string>();
  const steps = new Set<string>(), ports = new Set<string>();
  let lastOperator;
  for (const step of originalSteps) {
    const arity = new Map([['values', 0], ['derive', 1], ['select', 1], ['append', 2], ['group', 1]]).get(step.operator);
    assert(arity !== undefined, 'Unexpected operation in the original UNION/SUM fixture');
    assert.match(step.step_id, cid);
    assert(!steps.has(step.step_id), 'Distinct original logical occurrences required');
    steps.add(step.step_id);
    assert.equal(step.key?.version, 'actql-logical-step-key/0.1');
    assert.equal(step.key.compiled_plan_cid, plan.compiled_plan_cid);
    assert.equal(step.key.self_cid, step.step_id);
    assert.equal(step.key.stage_ordinal, 0, 'This SQL retains the independent one-stage WITH-set shape');
    assert.deepEqual(step.key.occurrence, {kind: 'operation', operation_ordinal: steps.size - 1});
    const stepPorts = step.ports;
    assert(Array.isArray(step.ports));
    const inputs = stepPorts.filter(port => port.role === 'input');
    const output = stepPorts.filter(port => port.role === 'output');
    assert.equal(inputs.length, arity, 'Retain every original input port');
    assert.equal(output.length, 1, 'Retain the original output port');
    assert.equal(step.ports.length, arity + 1);
    for (const port of step.ports) {
      assert.match(port.port_id, cid);
      assert(!ports.has(port.port_id), 'Distinct original logical ports required');
      ports.add(port.port_id);
      assert.equal(port.carrier, 'relation');
      if (port.role === 'input') {
        assert(port.source, 'Original input producer required');
        assert.equal(port.source.kind, 'logical_output', 'This source-free WITH uses same-stage producers');
        assert(outputs.has(port.source.output_port_id), 'Original earlier output port required');
        assert.equal(outputs.get(port.source.output_port_id), port.source.step_id,
          'Retain the exact earlier logical producer, not a truncated graph');
      }
    }
    outputs.set(output[0].port_id, step.step_id);
    counts.set(step.operator, (counts.get(step.operator) ?? 0) + 1);
    lastOperator = step.operator;
  }
  assert.equal(counts.get('values'), branches, 'Retain every literal SELECT seed');
  assert.equal(counts.get('derive'), branches, 'Retain every literal evaluation before its projection');
  assert.equal(counts.get('append'), branches - 1, 'Retain every UNION ALL occurrence');
  assert.equal(counts.get('group'), 1, 'Retain the original SUM aggregate');
  assert.equal(counts.get('select'), branches + 1, 'Retain branch projections and the final total projection');
  assert.equal(map.steps.length, 4 * branches + 1, 'Complete current fixture lowering, not a public planning limit');
  assert.equal(lastOperator, 'select', 'Retain the final aggregate projection');
  const planBytes = Buffer.byteLength(JSON.stringify(plan), 'utf8');
  if (branches === nativeDefaultUnionCases.at(-1)!.branches)
    assert(planBytes > 65536, 'The largest complete inner Plan must actually cross the former 64 KiB boundary');
  return {planBytes, logicalSteps: map.steps.length};
}

export async function observeNativeDefaultUnionMetadata({root, cli}: RootCli) {
  const project = join(root, 'ordinary-union-metadata');
  await cli(['init', '--template', 'source-free', project], root);
  const configuration = await readFile(join(project, 'actql.config.json'), 'utf8');
  assert.equal((JSON.parse(configuration) as {profile?: unknown}).profile, undefined, 'Ordinary default profile required');
  const rows = (text: string) => text.trim().split('\n').filter(Boolean).map(line => JSON.parse(line) as unknown);
  const observations = [];
  const retained: {runId: string; total: number}[] = [];
  for (const {branches, total} of nativeDefaultUnionCases) {
    const file = `union-${branches}.sql`;
    const sql = 'WITH t AS (' + Array.from({length: branches}, (_, index) =>
      `SELECT ${index} AS v`).join(' UNION ALL ') + ') SELECT SUM(v) AS total FROM t';
    await writeFile(join(project, file), sql, {flag: 'wx', mode: 0o600});
    const run = await cli(['run', file, '--format', 'sql', '--json'], project);
    const state = JSON.parse(run.stdout) as NativeRunState;
    assert.equal(state.version, 'actql-run-state/0.1');
    assert.equal(state.status, 'succeeded', `${branches}-branch admission must succeed`);
    assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
    assert(!retained.some(value => value.runId === state.run_id), 'Distinct original Runs required');
    await unlink(join(project, file));
    // Every command is a new actual installed process. The invalid input must
    // not poison the unchanged installation or cause Saved to reexecute SQL.
    await cli(['sql', 'SELECT )', '--format', 'json'], project, 1);
    assert.deepEqual(rows((await cli(['sql', 'SELECT 9821 AS n', '--format', 'jsonl'], project)).stdout), [{n: 9821}]);
    const saved = await cli(['result', state.run_id, '--format', 'jsonl'], project);
    assert.deepEqual(rows(saved.stdout), [{total}]);
    const status = JSON.parse((await cli(['status', '--run-id', state.run_id, '--json'], project)).stdout) as {
      kind: string; state: NativeRunState; ref: OriginalRef;
    };
    assert.equal(status.kind, 'local_saved_run_state');
    assert.equal(status.state?.version, 'actql-run-state/0.1');
    assert.equal(status.state.run_id, state.run_id, 'Observe the same originally returned Run');
    assert.equal(status.state.status, 'succeeded');
    const originalRef = status.ref;
    assert(originalRef && typeof originalRef === 'object' && !Array.isArray(originalRef));
    assert.equal(typeof originalRef.namespaceId, 'string'); assert(originalRef.namespaceId.length > 0);
    for (const field of ['authorityScopeCid', 'runDefinitionCid'] as const)
      assert.match(originalRef[field], /^sha256:[0-9a-f]{64}$/u);
    const explain = await cli(['explain', '--run', state.run_id, '--json'], project);
    const value = JSON.parse(explain.stdout) as SavedPlan;
    const plan = assertNativeUnionPlan(value, originalRef, branches);
    const again = await cli(['explain', '--run', state.run_id, '--json'], project);
    assert.equal(again.stdout, explain.stdout, 'Repeated cold Saved explain must retain exact bytes');
    assert.equal(await readFile(join(project, 'actql.config.json'), 'utf8'), configuration,
      'Acceptance must not widen the ordinary project profile');
    retained.push({runId: state.run_id, total});
    observations.push({branches, total, runId: state.run_id, coldSavedWithoutProgram: true,
      recoveryAfterInvalidQuery: true, repeatedExplainBytesIdentical: true,
      planBytes: plan.planBytes, logicalSteps: plan.logicalSteps, storedRunMetadataBytes: null,
      runElapsedMs: run.elapsedMs, savedElapsedMs: saved.elapsedMs,
      explainElapsedMs: explain.elapsedMs, repeatedExplainElapsedMs: again.elapsedMs});
  }
  for (const {runId, total} of retained) {
    assert.deepEqual(rows((await cli(['result', runId, '--format', 'jsonl'], project)).stdout), [{total}]);
  }
  return {profile: 'ordinary-unmodified-init', cases: observations, oldestSavedAfterLaterSubmissions: true};
}

async function observeNativeMockLargeDefaultResult({root, cli}: RootCli) {
  const project = join(root, 'mock-large-default-result');
  const program = 'large-default-result.json';
  await cli(['init', '--template', 'churn-risk-mock', project], root);
  const path = join(project, program);
  await writeFile(path, JSON.stringify(largeDefaultResultProgram), {flag: 'wx'});
  const state = JSON.parse((await cli(['run', program, '--format', 'json', '--json'], project)).stdout) as NativeRunState;
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  await unlink(path);
  const saved = await cli(['result', state.run_id, '--result', 'main', '--format', 'jsonl'], project);
  const result = assertLargeDefaultResult(saved.stdout.trimEnd().split('\n').map(line => JSON.parse(line)));
  assert.equal(Buffer.byteLength(saved.stdout), result.jsonlBytes);
  console.log(JSON.stringify({fixture: 'mock-large-default-result', runId: state.run_id, ...result}));
}

async function observeNativeMockInferItemCapacity({root, cli}: RootCli) {
  for (const testCase of mockInferItemCases) {
    const project = join(root, 'mock-items-' + testCase.name);
    await cli(['init', '--template', 'churn-risk-mock', project], root);
    const {format, text} = await prepareMockInferItemCase(project, testCase);
    const file = 'infer.' + format;
    await writeFile(join(project, file), text);
    const expectedStatus = testCase.sent > 0 ? 'succeeded' : 'failed';
    const execution = await cli(['run', file, '--format', format === 'aql' ? 'aql-text' : format, '--json'],
      project, testCase.sent > 0 ? 0 : 1);
    const state = JSON.parse(execution.stdout) as NativeRunState & {terminal_error?: {code: string}};
    assert.equal(state.status, expectedStatus, JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    const beforeCold = mockInferItemJournal(project);
    assert.equal(beforeCold.runs, 1);
    assert.equal(beforeCold.entries, testCase.sent);
    assert.equal(beforeCold.settlements, testCase.sent);
    const verifyResult = async () => {
      const result = await cli(['result', state.run_id, '--result', 'updates', '--format', 'jsonl'], project);
      const rows = result.stdout.trim().split('\n').map(line => JSON.parse(line));
      assertMockInferItemRows(rows, testCase.sent);
      return result.pid;
    };
    const initialReader = testCase.sent > 0 ? await verifyResult() : undefined;
    assert.deepEqual(mockInferItemJournal(project), beforeCold);
    await unlink(join(project, file));
    const cold = await cli(['status', state.run_id, '--json'], project);
    assert(execution.pid && cold.pid);
    assert.notEqual(execution.pid, cold.pid);
    const saved = JSON.parse(cold.stdout) as typeof state;
    assert.equal(saved.run_id, state.run_id);
    assert.equal(saved.status, expectedStatus);
    assert.equal(saved.control?.physical_stop, 'confirmed');
    if (testCase.sent > 0) {
      const coldReader = await verifyResult();
      assert(initialReader && coldReader);
      assert.notEqual(initialReader, coldReader);
    } else {
      assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
      assert.deepEqual(saved.terminal_error, state.terminal_error);
      assert.equal(beforeCold.publications, 0);
    }
    assert.deepEqual(mockInferItemJournal(project), beforeCold);
  }
}

export async function observeNativeFileSourceNumeric({root, cli}: RootCli) {
  const project = join(root, 'numeric-file-source');
  await cli(['init', '--template', 'churn-risk-mock', project], root);
  const program = join(project, 'numeric-source.sql');
  const source = join(project, 'mock/data.json');
  const original = await readFile(source);
  await writeFile(program, "SELECT SUM(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS total, AVG(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS average FROM snowflake.usage_30d", {flag: 'wx'});
  const checked = JSON.parse((await cli(['check', 'numeric-source.sql', '--format', 'sql', '--json'], project)).stdout) as NativeCheck;
  assert.equal(checked.outcome, 'completed'); assert.equal(checked.report.verdict, 'verified');
  assert.equal(checked.report.runnable.verdict, 'yes');
  const state = JSON.parse((await cli(['run', 'numeric-source.sql', '--format', 'sql', '--json'], project)).stdout) as NativeRunState;
  assert.equal(state.status, 'succeeded'); assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
  const resultRows = (text: string) => text.trim().split('\n').filter(Boolean).map(line => JSON.parse(line) as unknown);
  assert.deepEqual(resultRows((await cli(['result', state.run_id, '--format', 'jsonl'], project)).stdout), [{total: 16, average: 8}]);
  assert.deepEqual(await readFile(source), original, 'The read-only aggregate must not change its file Source');
  await unlink(program); await unlink(source);
  const rows = resultRows((await cli(['result', state.run_id, '--format', 'jsonl'], project)).stdout);
  assert.deepEqual(rows, [{total: 16, average: 8}]);
  return {checkRunnable: 'yes', rows, completeResultBeforeInputRemoval: true,
    coldSavedWithoutProgramOrSource: true};
}

// The exact same authored JSON is checked independently by the portable
// client_local_host fixture. Its 30 Units retain 33 physical tasks, including
// one real captured File Source; source-free UNION size is not its oracle.
export async function observeNativeFileTaskBoundary({root, cli, environment}: RootCli & WithEnvironment) {
  const project = join(root, 'file-task-boundary');
  await cli(['init', '--template', 'churn-risk-mock', project], root);
  const file = 'file-task-boundary.json', source = join(project, 'mock/data.json');
  const original = await readFile(source);
  const wire = await readFile(new URL('./fixtures/native-file-task-boundary.json', import.meta.url));
  await writeFile(join(project, file), wire, {flag: 'wx', mode: 0o600});
  const checked = JSON.parse((await cli(['check', file, '--format', 'json', '--json'], project)).stdout) as NativeCheck;
  assert.equal(checked.outcome, 'completed'); assert.equal(checked.report.verdict, 'verified');
  assert.equal(checked.report.runnable.verdict, 'yes');
  const command = async (args: readonly string[]) => {
    const flags = ['ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS'];
    const previous = flags.map(key => [key, environment[key]] as const);
    let record;
    try {
      for (const key of flags) environment[key] = '1';
      record = await cli(args, project);
    } finally {
      for (const [key, value] of previous) {
        if (value === undefined) delete environment[key]; else environment[key] = value;
      }
    }
    assert.equal(record.code, 0); assert.equal(record.signal, null);
    const native = nativeLauncherEnvelope(record.stderr, 'required').native;
    const groups = nativeProjectAcceptanceObservations(native);
    assert.equal(groups.length, 1, 'One original Native process required');
    assert.equal(groups[0].events.length, 0, 'No Model or Effect work in this File fixture');
    const rows = native.trimEnd().split('\n').map(line => {
      const space = line.indexOf(' ');
      return {marker: line.slice(0, space), value: JSON.parse(line.slice(space + 1)) as unknown};
    });
    const selectedMeta = rows.find(row => row.marker === 'ACTQL_NATIVE_TIMINGS');
    const meta = selectedMeta!.value as RecordingMeta;
    for (const key of ['initializing_drops', 'invalid_tags', 'invalid_amounts', 'clock_failures', 'stack_overflows'])
      assert.equal(meta[key], 0, `Incomplete Native File observation: ${key}`);
    assert.equal(meta.overflow, false);
    const closeRow = rows.find(row => row.marker === 'ACTQL_NATIVE_PHASE' && (row.value as NativePhase).tag === 5);
    const close = closeRow!.value as NativePhase;
    assert.equal(close.begins, 1, 'Observe the first original command cleanup, without a retry');
    assert.equal(close.ends, 1); assert.equal(close.active, 0); assert.equal(close.unmatched_end, 0);
    // Tag 5 surrounds the actual command cleanup. Successful exit is also
    // required; neither fact is independent physical FD/whole-Host ACK.
    return {record, pid: groups[0].pid};
  };
  const run = await command(['run', file, '--format', 'json', '--json']);
  const state = JSON.parse(run.record.stdout) as NativeRunState;
  assert.equal(state.version, 'actql-run-state/0.1'); assert.equal(state.status, 'succeeded');
  assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
  const rows = (text: string) => text.trim().split('\n').filter(Boolean).map(line => JSON.parse(line) as unknown);
  const first = await command(['result', state.run_id, '--result', 'answer', '--format', 'jsonl']);
  // The authored churn template contains two usage rows. Do not derive this
  // expectation from the compiler, a preview, or the delivered result itself.
  assert.deepEqual(rows(first.record.stdout), [{id: 2}]);
  assert.deepEqual(await readFile(source), original, 'The complete File Source must remain unchanged');
  await unlink(join(project, file)); await unlink(source);
  const cold = await command(['result', state.run_id, '--result', 'answer', '--format', 'jsonl']);
  assert.notEqual(cold.pid, first.pid, 'Saved must use a separate Native process');
  assert.deepEqual(rows(cold.record.stdout), [{id: 2}]);
  return {runId: state.run_id, rows: [{id: 2}], fixtureSha256: createHash('sha256').update(wire).digest('hex'),
    independentCheckedFixture: {tasks: 33, units: 30, acquisitions: 1, capturedPrefix: 1},
    firstCommandCleanupObserved: true, independentPhysicalAck: false,
    completeResultBeforeInputRemoval: true, coldSavedWithoutProgramOrSource: true};
}

// Read the actual delivered file, including its last row. A count, preview or
// aggregate alone cannot establish the contents of the original stored Result.
export async function verifyNativeNumericRows(path: string, count = 100000) {
  const input = createReadStream(path), lines = createInterface({input, crlfDelay: Infinity});
  const closed = new Promise<void>(resolve => input.once('close', resolve));
  let rows = 0, sum = 0n, squares = 0n;
  try {
    for await (const line of lines) {
      const row = JSON.parse(line) as {v0: number};
      assert(rows < count, 'Unexpected extra numeric Result row');
      assert.deepEqual(Object.keys(row), ['v0']);
      assert.equal(row.v0, rows, `Numeric Result row ${rows}`);
      const value = BigInt(row.v0);
      sum += value; squares += value * value; rows++;
    }
  } finally {lines.close(); input.destroy(); await closed;}
  const n = BigInt(count);
  assert.equal(rows, count, 'Complete numeric Result required');
  assert.equal(sum, n * (n - 1n) / 2n);
  assert.equal(squares, n * (n - 1n) * (2n * n - 1n) / 6n);
  return {rows, sum: String(sum), squares: String(squares)};
}

// Each cli call below launches the same installed Native entry in a new
// process. Its successful reply/exit is gated by the entry's real command
// cleanup; it is not independent FD inspection or a whole-Host stop claim.
export async function observeNativeNumericScale({project, cli, outputDirectory = project}:
  ProjectCli & {outputDirectory?: string}) {
  const count = 100000, input = join(project, 'numeric-scale.json');
  const first = join(outputDirectory, 'numeric-first.jsonl'), saved = join(outputDirectory, 'numeric-saved.jsonl');
  const program = {version: 'actql/0.1', id: 'numeric-scale',
    stages: [{id: 'main', inputs: {}, steps: [{as: 'v', values: {
      schema: {v0: {type: 'number', nullable: false}},
      rows: Array.from({length: count}, (_, v0) => ({v0})),
    }}], results: {rows: {from: 'v', fields: ['v0']}}}],
    results: {answer0: {from: {stage: 'main', result: 'rows'}}}};
  const wire = JSON.stringify(program), inputWireBytes = Buffer.byteLength(wire);
  assert(inputWireBytes > 1048576, 'The public JSON Source must exceed one MiB');
  await writeFile(input, wire, {flag: 'wx', mode: 0o600});
  const command = async (args: readonly string[]) => {
    const reply = await cli(args, project);
    assert.equal(reply.code, 0); assert.equal(reply.signal, null);
    return reply;
  };
  const original = JSON.parse((await command(['run', 'numeric-scale.json', '--format', 'json', '--json'])).stdout) as NativeRunState;
  assert.equal(original.version, 'actql-run-state/0.1');
  assert.equal(original.status, 'succeeded');
  assert.equal(typeof original.run_id, 'string'); assert(original.run_id.length > 0);
  await command(['result', original.run_id, '--result', 'answer0', '--format', 'jsonl', '--output', first]);
  const firstRows = await verifyNativeNumericRows(first, count);
  // No second submission or source-file fallback is available to Saved.
  await unlink(input);
  const restored = JSON.parse((await command(['status', original.run_id, '--json'])).stdout) as NativeRunState;
  assert.equal(restored.version, original.version);
  assert.equal(restored.run_id, original.run_id); assert.equal(restored.status, 'succeeded');
  await command(['result', original.run_id, '--result', 'answer0', '--format', 'jsonl', '--output', saved]);
  const savedRows = await verifyNativeNumericRows(saved, count);
  assert.deepEqual(savedRows, firstRows);
  return {scope: 'installed-native-json-source-values', inputWireBytes, runId: original.run_id,
    inputRemovedBeforeSaved: true, first: firstRows, saved: savedRows,
    cleanup: 'successful Native command cleanup before reply and process exit',
    independentFdInspection: false};
}

// Explicit operator configuration through the existing Native adopt path. The
// same installed assets/libraries remain originals; no product default changes
// and no accepted Host is reconfigured. The actual Owners still decide admission.
export async function prepareNativeNumericOperator({project, assets, libraries, runtimeWire, maxRows, maxArtifactRows = maxRows,
  journalRecordLimit = 8, includeSqlResult = false, additionalResultNames = [],
  stdoutFormats = ['jsonl'], resultPayloadBytes = 16777216, capacity: capacityOverrides}: OperatorOptions) {
  assert(Number.isSafeInteger(maxRows) && maxRows > 0 && maxRows <= 100000);
  assert.equal(typeof includeSqlResult, 'boolean');
  assert(Array.isArray(additionalResultNames));
  const resultNames = ['answer0', ...(includeSqlResult ? ['main'] : []), ...additionalResultNames];
  assert(resultNames.every(name => /^[a-z][a-z0-9_]*$/u.test(name)));
  assert.equal(new Set(resultNames).size, resultNames.length);
  // These are the explicit finite acceptance fixtures, not a product limit.
  assert([1, 2, 8].includes(journalRecordLimit));
  assert(isAbsolute(project) && isAbsolute(libraries.sqlite) && isAbsolute(libraries.crypto));
  assert.equal(typeof runtimeWire, 'string'); JSON.parse(runtimeWire);
  const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');
  const environment = JSON.parse(assets.environment) as ConfigurationEnvironment;
  delete environment.evidence_bundle_cid;
  const capacity = Object.assign(environment.host_policy_profile.capacity, numericPublicationCapacity(maxRows), capacityOverrides);
  if (maxArtifactRows === null) Reflect.deleteProperty(capacity, 'max_artifact_rows');
  else capacity.max_artifact_rows = maxArtifactRows;
  environment.evidence_bundle_cid = cid(environment);
  const policy: unknown = JSON.parse(assets['result-policy']), policyCid = cid(policy);
  const {dependencies, retainedPolicy, profile} = nativeFiniteRunPolicyFixture(policyCid);
  const principal = 'numeric-operator', connection = 'cli';
  const permission = (entry_id: string, resource: string, operations: readonly string[]) => ({entry_id, outcome: 'allow',
    principal: {any_of: [principal]}, connection: {any_of: [connection]},
    resource: {any_of: [resource]}, operation: {any_of: operations}, exclusions: []});
  // This existing Store owner uses its declared original property order.
  const storeWire = JSON.stringify({version: 'actql-local-store-owner/0.1',
    root: join(project, 'results'), principalId: principal});
  const storeCid = 'sha256:' + createHash('sha256').update(storeWire).digest('hex');
  const files = {
    'account.json': {version: 'actql-execution-account-config/0.1', account_id: principal,
      // Account wire admission requires ascending entry IDs. All result names
      // here are ASCII, and the read selection below keeps its requested order.
      entries: [permission('numeric-result', 'result/answer0', ['read']),
        ...additionalResultNames.toSorted().map(name => permission(`numeric-result-${name}`, `result/${name}`, ['read'])),
        permission('numeric-run', 'run', ['cancel', 'publish', 'read', 'submit']),
        ...(includeSqlResult ? [permission('numeric-sql-result', 'result/main', ['read'])] : [])]},
    'environment.json': environment,
    'run.json': {version: 'actql-config/0.1', native: {run: {
      namespace_id: 'numeric', store_name: 'results', store_authority_cid: storeCid,
      ...numericResultStore,
      result_payload_bytes: resultPayloadBytes, retention_policy_wire: canonicalText(retainedPolicy),
      source_free: {registry: assets.registry, values: assets.values, fragment: assets.fragment,
        ordered: assets.ordered, result_policy_cid: policyCid, result_policy_wire: assets['result-policy']},
    }}},
    'read.json': {version: 'actql-config/0.1', native: {result_read: {
      enabled: true, principal, connection, result_names: resultNames, formats: stdoutFormats,
      purpose: 'cli-read', sink: 'stdout', data_policy_cids: [policyCid], max_bytes: 16777216,
      max_uses: 1, run_policy_profile_cid: cid(profile),
      run_file: 'run.json', retention_file: 'retention.json', store_file: 'store.json',
    }}},
    'retention.json': dependencies,
    'profile.json': profile,
    'operator.json': {version: 'actql-config/0.1', account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: environment.evidence_bundle_cid},
      local: {account_id: principal, principal, connection, state_parent: project, state_name: localSqliteFormat.storeLocation.stateDirectory,
        managed_root: project, sqlite_library: libraries.sqlite, signature_library: libraries.crypto,
        submission_ttl_ms: 86400000, journal_record_limit: journalRecordLimit, journal_snapshot_bytes: 8388608,
        installation_files: ['run.json', 'read.json', 'retention.json', 'store.json', 'runtime.json', 'profile.json', 'file-read.json'],
        run_file: 'run.json', read_file: 'read.json', run_policy_profile_file: 'profile.json'},
    }},
  };
  // File output has its own adopted selection; a later --output destination
  // cannot manufacture it from the stdout read original.
  const fileRead = structuredClone(files['read.json']);
  Object.assign(fileRead.native.result_read, {sink: 'file', purpose: 'cli-file', formats: ['jsonl']});
  await mkdir(project, {mode: 0o700});
  for (const [name, value] of Object.entries({...files, 'file-read.json': fileRead})) {
    await writeFile(join(project, name), canonicalText(value), {flag: 'wx', mode: 0o600});
  }
  await writeFile(join(project, 'store.json'), storeWire, {flag: 'wx', mode: 0o600});
  await writeFile(join(project, 'runtime.json'), runtimeWire, {flag: 'wx', mode: 0o600});
  return {configuration: ['--mode', 'local', '--config-root', project, '--config-file', 'operator.json'],
    environmentCid: environment.evidence_bundle_cid, maxRows};
}

// Keep the existing finite Native operator profile. Each CLI invocation
// opens the same project in a new process, including the Saved read.
export async function observeNativeSealedResult({project, cli, assets, libraries, runtimeWire, entry}:
  OperatorMaterials & ProjectCli & {entry: (typeof sealedResultCases)[number]}) {
  const {configuration} = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire,
    maxRows: 100000, additionalResultNames: ['answer']});
  const command = (args: readonly string[]) => cli([...configuration, ...args], project);
  await command(['adopt', '--initialize-signing', '--json']);
  const output = project + '-output';
  await mkdir(output, {mode: 0o700});
  const input = 'query.json';
  const saved = join(output, 'saved.jsonl');
  await writeFile(join(project, input), JSON.stringify(sealedResultProgram(entry)), {flag: 'wx'});
  const started = await command(['run', input, '--format', 'json', '--json']);
  const state = JSON.parse(started.stdout) as NativeRunState;
  assert.equal(state.status, 'succeeded');
  assert(state.run_id);
  await unlink(join(project, input));
  await command(['result', state.run_id, '--result', 'answer', '--format', 'jsonl', '--output', saved]);
  const stream = createReadStream(saved);
  const lines = createInterface({input: stream, crlfDelay: Infinity});
  try {
    async function* parsedRows() {for await (const line of lines) yield JSON.parse(line);}
    await verifySealedResultRows(entry, parsedRows());
  } finally {
    lines.close();
    stream.destroy();
  }
  return verifySealedResultIdentity(entry, project);
}

// Independently reopen the same native holding with the source removed.
async function observeNativeTerminalContent({project, binary, environment, assets, libraries, runtimeWire, records}:
  OperatorMaterials & WithEnvironment & {binary: string; records: {push(record: AttemptRecord): unknown}}) {
  const variant = 'terminal-content';
  const {path, source, result} = terminalMockScenario(variant);
  const {configuration} = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire,
    maxRows: 16, additionalResultNames: [result]});
  await writeFile(join(project, path), source, {flag: 'wx', mode: 0o600});
  const phases: {phase: string; pid: number; firstClose: true; workEvents: 0}[] = [];
  async function cli(phase: string, args: readonly string[]) {
    const record: AttemptRecord = {phase, args};
    records.push(record);
    try {
      const output = await captureNativeMockCommand(binary, [...configuration, ...args], {
        cwd: project, env: environment, stderrPath: join(project, `${phase}.stderr`),
        timeout: 90_000, maxBuffer: 65_536,
      });
      Object.assign(record, output, {code: 0, signal: null});
    } catch (error) {
      const failure = error as ChildFailure;
      Object.assign(record, {pid: failure.pid, code: failure.exitCode, signal: failure.signal,
        stdout: failure.stdout, stderr: failure.stderr});
      throw error;
    }
    assert(typeof record.pid === 'number' && typeof record.stdout === 'string' && typeof record.stderr === 'string');
    const [observation, ...extra] = nativeProjectAcceptanceObservations(record.stderr);
    assert.equal(extra.length, 0);
    assert.equal(observation.pid, record.pid);
    assert.deepEqual(observation.events, []);
    assert(phases.every(original => original.pid !== record.pid), 'Use separate Native processes');
    const lines = record.stderr.split('\n');
    const [close] = lines.filter(line => line.startsWith('ACTQL_NATIVE_PHASE '))
      .map(line => JSON.parse(line.slice('ACTQL_NATIVE_PHASE '.length)) as NativePhase).filter(item => item.name === 'close');
    assert.deepEqual([close?.begins, close?.ends, close?.active, close?.unmatched_end], [1, 1, 0, 0]);
    if (phase === 'serialized-saved') {
      const counters = lines.filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
        .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)) as WorkCounter)
        .filter(counter => [66, 67, 68, 69].includes(counter.tag))
        .sort((left, right) => left.tag - right.tag);
      assert.deepEqual(counters.map(({tag, count}) => [tag, count]), [[66, 0], [67, 0], [68, 0], [69, 0]]);
    }
    phases.push({phase, pid: record.pid, firstClose: true, workEvents: 0});
    return record.stdout;
  }
  assert.equal(JSON.parse(await cli('serialized-adopt', ['adopt', '--initialize-signing', '--json'])).kind,
    'local_host_adopted');
  const check = JSON.parse(await cli('serialized-check', ['check', path, '--format', 'json', '--json'])) as NativeCheck;
  assert.equal(check.report.verdict, 'verified');
  assert.equal(check.report.runnable.verdict, 'yes');
  const state = JSON.parse(await cli('serialized-run', ['run', path, '--format', 'json', '--json'])) as NativeRunState;
  assert.equal(state.version, 'actql-run-state/0.1');
  assert.equal(state.status, 'succeeded');
  assert.match(state.run_id, /\S/u);
  assert.deepEqual(Object.keys(state.result_availability), [result]);
  const resultArgs = ['result', state.run_id, '--result', result, '--format', 'jsonl'];
  const original = JSON.parse(await cli('serialized-result', resultArgs));
  checkTerminalMockRows(variant, [original]);

  const store = join(project, 'results');
  const [leaf, ...other] = (await readdir(store)).filter(name => /^captured-content-[0-9a-f]{64}$/u.test(name));
  assert(leaf, 'Expected the original Native Content payload');
  assert.deepEqual(other, []);
  const holding = join(store, leaf);
  const bytes = Buffer.from('{"id":1}\n{"id":2}\n');
  const first = await lstat(holding, {bigint: true});
  assert(first.isFile());
  assert.equal(first.size, BigInt(bytes.length));
  assert.deepEqual(await readFile(holding), bytes);

  await unlink(join(project, path));
  const saved = JSON.parse(await cli('serialized-saved', resultArgs));
  checkTerminalMockRows(variant, [saved]);
  assert.deepEqual(saved, original);
  const last = await lstat(holding, {bigint: true});
  assert.deepEqual([last.dev, last.ino, last.mtimeNs, last.ctimeNs],
    [first.dev, first.ino, first.mtimeNs, first.ctimeNs]);
  assert.deepEqual(await readFile(holding), bytes);
  assert.deepEqual((await readdir(store)).filter(name => /^captured-content-[0-9a-f]{64}$/u.test(name)), [leaf]);
  return {runId: state.run_id, phases, result: saved,
    programSha256: createHash('sha256').update(source).digest('hex'), originalPayloadBytes: bytes.length,
    originalPayloadSha256: createHash('sha256').update(bytes).digest('hex'), coldSavedWithoutProgram: true};
}

// This golden stream was independently decoded with Apache PyArrow 21.0.0
// to verify the ordered schema and values, including the full Int64 range.
export async function observeNativeSavedArrow({project, assets, libraries, runtimeWire, cli, readArrow}:
  OperatorMaterials & {cli: Cli; readArrow: (args: readonly string[], cwd: string) => Promise<Buffer>}) {
  const {configuration} = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire,
    maxRows: 16, stdoutFormats: ['arrow', 'jsonl']});
  const program = {version: 'actql/0.1', id: 'arrow-delivery', stages: [{id: 'main', inputs: {},
    steps: [{as: 'v', values: {
      schema: {s: {type: 'string', nullable: true}, i: {type: 'int64', nullable: true},
        b: {type: 'boolean', nullable: true}, n: {type: 'number', nullable: true}},
      rows: [{s: '\ufeff🌙\0', i: '9223372036854775807', b: true, n: 1.5},
        {s: '', i: '-9223372036854775808', b: false, n: -2.25},
        {s: null, i: null, b: null, n: null}],
    }}], results: {rows: {from: 'v', fields: ['s', 'i', 'b', 'n']}}}],
    results: {answer0: {from: {stage: 'main', result: 'rows'}}}};
  const input = join(project, 'arrow-source.json');
  await writeFile(input, JSON.stringify(program), {flag: 'wx', mode: 0o600});
  await cli([...configuration, 'adopt', '--initialize-signing', '--json'], project);
  const reply = await cli([...configuration, 'run', 'arrow-source.json', '--format', 'json', '--json'], project);
  const run = JSON.parse(reply.stdout) as NativeRunState;
  assert.equal(run.status, 'succeeded');
  await unlink(input);
  const store = join(project, 'results');
  const payloads = (await readdir(store)).filter(name => /^payload-[0-9a-f]{64}$/u.test(name));
  assert.equal(payloads.length, 1);
  const payload = join(store, payloads[0]);
  const physical = await readFile(payload);
  const before = await lstat(payload, {bigint: true});
  const selection = [...configuration, 'result', run.run_id, '--result', 'answer0', '--format'];
  const text = await cli([...selection, 'jsonl'], project);
  assert.deepEqual(text.stdout.trimEnd().split('\n').map(line => JSON.parse(line)),
    program.stages[0].steps[0].values.rows);
  const arrow = await readArrow([...selection, 'arrow'], project);
  const arrowSha256 = createHash('sha256').update(arrow).digest('hex');
  assert.equal(arrow.length, 712);
  assert.equal(arrowSha256, '94bd427d51c28f567b48c93164dd034c9441fb209601e79c108d02e902405720');
  assert.deepEqual(arrow.subarray(-8), Buffer.from('ffffffff00000000', 'hex'));
  const after = await lstat(payload, {bigint: true});
  assert.deepEqual([after.dev, after.ino, after.ctimeNs, after.mtimeNs],
    [before.dev, before.ino, before.ctimeNs, before.mtimeNs]);
  assert.deepEqual(await readFile(payload), physical);
  assert.deepEqual((await readdir(store)).filter(name => /^payload-[0-9a-f]{64}$/u.test(name)), payloads);
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = pathToFileURL(join(project, stateDirectory, journalDatabaseFile));
  database.searchParams.set('immutable', '1');
  // All CLI children have exited. Observe the durable receipts without
  // creating another Read attempt or writing to the fixture's Journal.
  const journal = new DatabaseSync(database, {readOnly: true});
  try {
    const receipts = journal.prepare(`SELECT CAST(body AS TEXT) AS receipt FROM actql_records
      WHERE namespace = 'publication_contract'
        AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-delivery-receipt/0.1'`)
      .all().map(({receipt}) => JSON.parse(String(receipt)) as {
        delivered_byte_count: number; delivered_sha256: string; result_artifact_cid: string;
        result_manifest_cid: string; serialization_contract_cid: string
      });
    assert.equal(receipts.length, 2);
    const delivered = receipts.find(receipt => receipt.delivered_sha256 === arrowSha256);
    const jsonl = receipts.find(receipt => receipt.delivered_sha256 === createHash('sha256').update(text.stdout).digest('hex'));
    assert(delivered && jsonl, 'Both outputs have a durable receipt over the exact byte stream');
    assert.equal(delivered.delivered_byte_count, arrow.length);
    assert.equal(delivered.result_artifact_cid, jsonl.result_artifact_cid);
    assert.equal(delivered.result_manifest_cid, jsonl.result_manifest_cid);
    assert.notEqual(delivered.serialization_contract_cid, jsonl.serialization_contract_cid);
  } finally {
    journal.close();
  }
  return {runId: run.run_id, arrowBytes: arrow.length, arrowSha256,
    physicalSha256: createHash('sha256').update(physical).digest('hex'), coldSavedWithoutProgram: true};
}

// This reads the original closed typed diagnostic from this deliberately
// exhausted fixture. A generic refusal, Unknown or process exit is insufficient.
export function requireNativeJournalCapacityRefusal(record: NativeReply) {
  assert.equal(record.code, 1); assert.equal(record.signal, null);
  assert.equal(record.stdout, '');
  const envelope = nativeLauncherEnvelope(record.stderr, 'required');
  const lines = envelope.native.trimEnd().split('\n');
  const diagnostics = lines.filter(line => line.startsWith('ACTQL_NATIVE_'));
  const publicLines = lines.filter(line => !line.startsWith('ACTQL_NATIVE_'));
  assert.equal(publicLines.length, 1);
  // Fresh submissions keep the CLI's original reconciliation IDs and warning;
  // these are correlation data, not permission to retry or absence evidence.
  assert.match(publicLines[0], /^actql-native-client: LocalSubmissionAcceptanceUnavailable originalSubmissionRequestId=sha256:[0-9a-f]{64} originalOperationAttemptId=cli-[0-9a-f]{64} \(reconcile with lookup-request; do not resend this operation\)$/u);
  const groups = nativeProjectAcceptanceObservations(diagnostics.join('\n') + '\n');
  assert.equal(groups.length, 1); assert.equal(groups[0].events.length, 0);
  const values = <Value,>(prefix: string) => diagnostics.filter(line => line.startsWith(prefix))
    .map(line => JSON.parse(line.slice(prefix.length)) as Value);
  const metadata = values<RecordingMeta>('ACTQL_NATIVE_TIMINGS ')[0];
  for (const name of ['initializing_drops', 'invalid_tags', 'invalid_amounts',
    'clock_failures', 'stack_overflows']) assert.equal(metadata[name], 0);
  assert.equal(metadata.overflow, false);
  const counters = new Map(values<WorkCounter>('ACTQL_NATIVE_COUNTER ').map(row => [row.tag, row.count]));
  // Slot 8 also contains the returned Read inventory's retained peak. Keep
  // that observation untouched; it cannot count Native failed acceptances.
  assert.equal(counters.get(10), 7, 'Original Journal failure required');
  assert.equal(counters.get(11), 5001, 'Original Journal CapacityExceeded required');
  // This admission failure precedes business preparation in local_start.mbt.
  // Compute cleanup also uses slots 14/15: do not read transaction tags after
  // business work or an ambiguous/missing domain observation.
  const phases = values<NativePhase>('ACTQL_NATIVE_PHASE ');
  for (const tag of [2, 3, 4]) {
    const phase = phases.find(row => row.tag === tag);
    assert(phase!.begins === 0 && phase!.ends === 0 && phase!.active === 0,
      'Only the original pre-business Journal admission failure qualifies');
  }
  for (const tag of [60, 61, 62, 63]) assert.equal(counters.get(tag), 0,
    'Compute inventory overlap or unavailable observation cannot qualify transaction tags');
  assert([0, 2].includes(counters.get(14)!), 'Transaction Unknown cannot qualify this refusal');
  const close = phases.find(row => row.tag === 5);
  assert(close!.begins > 0 && close!.begins === close!.ends && close!.active === 0 &&
    close!.unmatched_end === 0, 'The original failed command must complete its first cleanup');
  return {pid: groups[0].pid, publicFailure: 'LocalSubmissionAcceptanceUnavailable',
    originalCause: 'Journal.CapacityExceeded', firstCommandCleanupObserved: true,
    independentPhysicalAck: false,
    nativeFailedAcceptanceCount: {status: 'unavailable', counterTag: 8,
      reason: 'shared-with-original-read-inventory'}};
}

export async function observeNativeJournalExhaustion({project, cli, assets, libraries,
  runtimeWire, environment}: OperatorMaterials & ProjectCli & WithEnvironment) {
  await mkdir(project, {mode: 0o700});
  const observations: JournalObservation[] = [];
  for (const limit of [1, 2]) {
    const root = join(project, `limit-${limit}`);
    const selected = await prepareNativeNumericOperator({project: root, assets, libraries,
      runtimeWire, maxRows: 16, journalRecordLimit: limit});
    const operator = (args: readonly string[], code = 0) => cli([...selected.configuration, ...args], root, code);
    assert.equal(JSON.parse((await operator(['adopt', '--initialize-signing', '--json'])).stdout).kind,
      'local_host_adopted');
    const retained: {runId: string; expected: {id: number}[]}[] = [];
    for (let index = 0; index <= limit; index++) {
      const file = `intent-${index}.json`, expected = [{id: index + 1}];
      const document = {version: 'actql/0.1', id: `journal-${limit}-${index}`,
        stages: [{id: 'main', inputs: {}, steps: [{as: 'values', values: {
          schema: {id: {type: 'number', nullable: false}}, rows: expected,
        }}], results: {rows: {from: 'values', fields: ['id']}}}],
        results: {answer0: {from: {stage: 'main', result: 'rows'}}}};
      await writeFile(join(root, file), JSON.stringify(document), {flag: 'wx', mode: 0o600});
      if (index === limit) {
        const flags = ['ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS'];
        const previous = flags.map(key => [key, environment[key]] as const);
        let refused;
        try {
          for (const key of flags) environment[key] = '1';
          refused = requireNativeJournalCapacityRefusal(await operator(
            ['run', file, '--format', 'json', '--json'], 1));
        } finally {
          for (const [key, value] of previous) {
            if (value === undefined) delete environment[key]; else environment[key] = value;
          }
        }
        observations.push({limit, acceptedSubmissions: retained.length,
          failedFreshSubmissionAttempts: 1, refusal: refused});
        continue;
      }
      const state = JSON.parse((await operator(['run', file, '--format', 'json', '--json'])).stdout) as NativeRunState;
      assert.equal(state.status, 'succeeded');
      assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
      assert(!retained.some(value => value.runId === state.run_id));
      retained.push({runId: state.run_id, expected});
      await unlink(join(root, file));
    }
    for (const {runId, expected} of retained) {
      const result = await operator(['result', runId, '--result', 'answer0', '--format', 'jsonl']);
      assert.deepEqual(result.stdout.trim().split('\n').map(line => JSON.parse(line) as unknown), expected);
    }
    const original = observations.at(-1);
    assert(original);
    original.allOriginalSavedAfterRefusal = true;
  }
  return {scope: 'explicit-finite-Journal-policy', observations,
    historyDeletion: false, postAdoptionPolicyChange: false};
}

export async function observeNativeInlineValuesJournalCapacity({project, cli, assets, libraries, runtimeWire}:
  OperatorMaterials & ProjectCli) {
  const {configuration} = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire, maxRows: 100000});
  const command = (args: readonly string[], code = 0) => cli([...configuration, ...args], project, code);
  await command(['adopt', '--initialize-signing', '--json']);
  const program = JSON.stringify({version: 'actql/0.1', id: 'inline-values-journal-capacity',
    stages: [{id: 'main', inputs: {}, steps: [{as: 'v', values: {
      schema: {x: {type: 'number', nullable: false}}, rows: [{x: 1}, {x: 2}],
    }}], results: {rows: {from: 'v', fields: ['x']}}}],
    results: {answer0: {from: {stage: 'main', result: 'rows'}}}});
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  type ObservedState = NativeRunState & {
    revision: number; updated_at: string; result_available: boolean; next_action: unknown;
  };
  const digest = (wire: string) => createHash('sha256').update(wire).digest('hex');
  const observe = () => {
    const journal = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const submissions = journal.prepare(`SELECT record_key, revision, length(body) AS bytes, CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = 'client_submitted_intents' ORDER BY record_key`).all();
      assert.equal(submissions.length, 1);
      const row = submissions[0];
      assert(typeof row.record_key === 'string' && typeof row.revision === 'number'
        && typeof row.bytes === 'number' && typeof row.body === 'string');
      const {run_state_original: stateOriginal, run_state_revision: stateRevision, run_state_key: stateKey,
        ...submission} = JSON.parse(row.body) as {run_state_original: string; run_state_revision: number; run_state_key: string};
      const {state, ...original} = JSON.parse(stateOriginal) as {state: string; manifest: string; run_definition_cid: string};
      assert(typeof original.manifest === 'string' && typeof original.run_definition_cid === 'string');
      const savedRows = journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('client_run_execution_decisions', 'client_runs', 'public_index')
        ORDER BY namespace, record_key`).all();
      assert.deepEqual(savedRows.map(value => value.namespace), ['client_run_execution_decisions', 'client_runs', 'public_index']);
      return {
        submission: {key: row.record_key, identity: digest(JSON.stringify(submission)),
          binding: digest(JSON.stringify(original))},
        savedRows: savedRows.map(({body, ...key}) => {
          assert(body instanceof Uint8Array);
          return {...key, digest: createHash('sha256').update(body).digest('hex')};
        }),
        observed: {revision: row.revision, bytes: row.bytes, digest: digest(row.body), stateKey, stateRevision,
          state: JSON.parse(state) as ObservedState},
      };
    } finally {journal.close();}
  };
  const assertAvailability = (state: ObservedState, available: boolean) => {
    assert.equal(state.result_available, available);
    assert.deepEqual(state.next_action, {kind: available ? 'read_result' : 'refresh_availability', results: ['answer0']});
    assert.deepEqual(Object.keys(state.result_availability), ['answer0']);
    const answer = state.result_availability.answer0 as {state: string; reason: string};
    assert.equal(answer.state, available ? 'available' : 'unknown');
    assert.equal(answer.reason, available ? 'confirmed_present' : 'verification_pending');
  };

  await writeFile(join(project, 'values.json'), ' '.repeat(262144) + program, {flag: 'wx', mode: 0o600});
  const run = await command(['run', 'values.json', '--format', 'json', '--json']);
  const valuesRun = JSON.parse(run.stdout) as ObservedState;
  assert.equal(valuesRun.status, 'succeeded');
  assert.equal(valuesRun.control?.physical_stop, 'confirmed');
  assertAvailability(valuesRun, false);
  const saved = observe();
  assert(saved.observed.bytes > 262144);
  assertAvailability(saved.observed.state, false);
  assert.equal(saved.observed.state.run_id, valuesRun.run_id);
  assert.equal(saved.observed.stateRevision, valuesRun.revision);
  await unlink(join(project, 'values.json'));

  const status = await command(['status', valuesRun.run_id, '--json']);
  const cold = JSON.parse(status.stdout) as ObservedState;
  assert.equal(cold.run_id, valuesRun.run_id);
  assert.equal(cold.status, 'succeeded');
  assert.deepEqual(cold.control, valuesRun.control);
  assertAvailability(cold, true);
  const observed = observe();
  assert.deepEqual(observed.submission, saved.submission);
  assert.deepEqual(observed.savedRows, saved.savedRows);
  assert(observed.observed.bytes > 262144);
  assert.equal(observed.observed.revision, saved.observed.revision + 1);
  assert.equal(observed.observed.stateRevision, saved.observed.stateRevision + 1);
  assert.equal(observed.observed.stateRevision, cold.revision);
  assert.notEqual(observed.observed.stateKey, saved.observed.stateKey);
  // Availability has its own observation revision. Keep every other saved
  // Run state field, including the physical stop, exactly as it was.
  assert.deepEqual(observed.observed.state, {
    ...saved.observed.state,
    revision: cold.revision,
    updated_at: cold.updated_at,
    next_action: cold.next_action,
    result_available: cold.result_available,
    result_availability: cold.result_availability,
  });
  assert.deepEqual(observed.observed.state, cold);

  const result = await command(['result', valuesRun.run_id, '--format', 'jsonl']);
  assert.deepEqual(result.stdout.trim().split('\n').map(row => JSON.parse(row)), [{x: 1}, {x: 2}]);
  assert.deepEqual(observe(), observed);
  const pids = [run.pid, status.pid, result.pid];
  assert(pids.every(pid => typeof pid === 'number') && new Set(pids).size === 3);
  return {savedBytes: saved.observed.bytes, sameRun: true, additionalSubmissions: 0};
}

export async function observeNativeNumericOperatorScale({project, cli, assets, libraries, runtimeWire}:
  OperatorMaterials & ProjectCli) {
  const selected = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire, maxRows: 100000});
  const operator = (args: readonly string[], cwd = project, code = 0) => cli([...selected.configuration, ...args], cwd, code);
  const adopted = await operator(['adopt', '--initialize-signing', '--json']);
  assert.equal(JSON.parse(adopted.stdout).kind, 'local_host_adopted');
  // Presentation output must be outside the adopted managed namespace. Keep
  // its original protected boundary; select a distinct owned directory instead.
  const outputDirectory = project + '-output';
  await mkdir(outputDirectory, {mode: 0o700});
  const result = await observeNativeNumericScale({project, cli: operator, outputDirectory});
  // A distinct fresh operator deliberately selects a lower finite row policy.
  // Its original refusal is neither retried nor a reason to weaken enforcement.
  const lowProject = project + '-low-policy';
  const low = await prepareNativeNumericOperator({project: lowProject, assets, libraries, runtimeWire,
    maxRows: 1, includeSqlResult: true});
  const lowCli = (args: readonly string[], code = 0) => cli([...low.configuration, ...args], lowProject, code);
  await lowCli(['adopt', '--initialize-signing', '--json']);
  const small = {version: 'actql/0.1', id: 'numeric-low-policy', stages: [{id: 'main', inputs: {},
    steps: [{as: 'v', values: {schema: {v0: {type: 'number', nullable: false}}, rows: [{v0: 0}, {v0: 1}]}}],
    results: {rows: {from: 'v', fields: ['v0']}}}],
    results: {answer0: {from: {stage: 'main', result: 'rows'}}}};
  await writeFile(join(lowProject, 'low.json'), JSON.stringify(small), {flag: 'wx', mode: 0o600});
  const refused = await lowCli(['run', 'low.json', '--format', 'json', '--json'], 1);
  assert.equal(refused.stdout, ''); assert.equal(refused.signal, null);
  // Statically excessive Values rows are RowsExceeded/InvalidInput in the
  // existing checker; this is distinct from an unclassified preparation failure.
  assert.equal(JSON.parse(refused.stderr).code, 'ACTQL_E_PROGRAM_INVALID');
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const readRecords = () => nativeCapacityRunRecords(join(lowProject, stateDirectory, journalDatabaseFile));
  const lowUnionRowPolicy = await observeNativeUnionRowPolicy({project: lowProject, readRecords,
    cli: (args, cwd, code = 0) => {
      assert.equal(cwd, lowProject);
      return lowCli(args, code);
    }});
  return {...result, operator: {environmentCid: selected.environmentCid, maxRows: selected.maxRows,
    lowPolicyRows: low.maxRows, lowPolicyRefused: true, lowUnionRowPolicy}};
}

export function nativeResourceShapeFixtures() {
  const values = (schema: Readonly<Record<string, {type: string; nullable: boolean}>>, rows: readonly ResourceRow[]) => ({schema, rows: rows.map(row => Object.fromEntries(
    Object.entries(row).map(([key, value]) => [key, typeof value === 'string' ? {literal: value} : value])))});
  const program = (id: string, steps: readonly object[], fields: readonly string[]) => ({version: 'actql/0.1', id,
    stages: [{id: 'main', inputs: {}, steps, results: {rows: {from: 'output', fields}}}],
    results: {answer0: {from: {stage: 'main', result: 'rows'}}}});
  const textSchema = {id: {type: 'number', nullable: false}, text: {type: 'string', nullable: false}};
  const longRows = [{id: 0, text: 'a'.repeat(524288)}, {id: 1, text: 'b'.repeat(524288)}];
  const unicodeRows = ['日本語😀', 'e\u0301', 'é', '"\\\b\f\n\r\t\u0000\u001f', '\u2028\u2029']
    .map((text, id) => ({id, text: text.repeat(128)}));
  const payload = 'expand:'.repeat(585), copies = Array.from({length: 512}, (_, copy) => ({copy}));
  return [
    {id: 'few-long-strings', key: 'id', expectedRows: longRows,
      program: program('few-long-strings', [{as: 'output', values: values(textSchema, longRows)}], ['id', 'text'])},
    {id: 'unicode-escapes', key: 'id', expectedRows: unicodeRows,
      program: program('unicode-escapes', [{as: 'output', values: values(textSchema, unicodeRows)}], ['id', 'text'])},
    {id: 'small-input-large-output', key: 'copy', expectedRows: copies.map(({copy}) => ({text: payload, copy})),
      program: program('small-input-large-output', [
        {as: 'left_rows', values: values({text: {type: 'string', nullable: false}}, [{text: payload}])},
        {as: 'right_rows', values: values({copy: {type: 'number', nullable: false}}, copies)},
        {as: 'output', from: 'left_rows', cross_join: {
          with: 'right_rows', select: {text: 'left.text', copy: 'right.copy'}}},
      ], ['text', 'copy'])},
  ];
}

// JSON Lines delimit records with LF, not Unicode line/paragraph separators.
// Keep stream backpressure and buffer only the current record plus one chunk;
// do not turn the complete Result into an in-memory array of lines.
async function* nativeJsonlLines(input: ReadStream) {
  input.setEncoding('utf8');
  let pending = '';
  for await (const chunk of input) {
    pending += chunk;
    let start = 0, end;
    while ((end = pending.indexOf('\n', start)) !== -1) {
      yield pending.slice(start, end);
      start = end + 1;
    }
    pending = pending.slice(start);
  }
  if (pending.length) yield pending;
}

// Compare every actual delivered scalar, including Unicode normalization and
// escaped controls. Neither a preview nor a digest alone is this oracle.
export async function verifyNativeResourceRows(path: string, expectedRows: readonly ResourceRow[], keyField = 'id') {
  const expected = new Map<number, ResourceRow>(), seen = new Set<number>();
  for (const row of expectedRows) {
    const key = row[keyField];
    assert(typeof key === 'number' && Number.isSafeInteger(key)); assert(!expected.has(key), 'Unique expected resource key required');
    expected.set(key, row);
  }
  const input = createReadStream(path), lines = nativeJsonlLines(input);
  const closed = new Promise<void>(resolve => input.once('close', resolve));
  let rows = 0;
  try {
    for await (const line of lines) {
      assert(rows < expectedRows.length, 'Unexpected extra resource Result row');
      const row = JSON.parse(line) as ResourceRow;
      assert(row !== null && typeof row === 'object' && !Array.isArray(row), 'Resource Result object required');
      const key = row[keyField];
      assert(typeof key === 'number' && expected.has(key), 'Unexpected resource Result key');
      assert(!seen.has(key), 'Duplicate resource Result key');
      assert.deepEqual(row, expected.get(key), `Resource Result key ${key}`);
      seen.add(key); rows++;
    }
  } finally {input.destroy(); await closed;}
  assert.equal(rows, expectedRows.length, 'Complete resource Result required');
  // Every keyed row above has now been compared in full. Hash that verified
  // content in key order, not unspecified product traversal or delivery order.
  const content = createHash('sha256');
  for (const key of [...expected.keys()].sort((a, b) => a - b)) {
    content.update(canonicalText(expected.get(key)) + '\n');
  }
  return {rows, contentSha256: content.digest('hex'), wireBytes: (await lstat(path)).size};
}

export async function observeNativeResourceOperatorShapes({project, cli, assets, libraries, runtimeWire}:
  OperatorMaterials & ProjectCli) {
  const selected = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire, maxRows: 1024});
  const command = async (args: readonly string[]) => {
    const reply = await cli([...selected.configuration, ...args], project);
    assert.equal(reply.code, 0); assert.equal(reply.signal, null);
    return reply;
  };
  assert.equal(JSON.parse((await command(['adopt', '--initialize-signing', '--json'])).stdout).kind,
    'local_host_adopted');
  const outputDirectory = project + '-output';
  await mkdir(outputDirectory, {mode: 0o700});
  const observations = [];
  for (const fixture of nativeResourceShapeFixtures()) {
    observations.push(await observeNativeResourceOperatorShape({project, cli,
      configuration: selected.configuration, fixture, outputDirectory,
      verifyRows: verifyNativeResourceRows}));
  }
  return {scope: 'installed-native-json-source-resource-shapes', observations,
    operator: {environmentCid: selected.environmentCid, maxRows: selected.maxRows},
    cleanup: 'successful Native command cleanup before reply and process exit',
    independentFdInspection: false};
}

// Registry close permits provisional observations only. The consumer must still
// exit and complete owned-scratch cleanup before the parent can publish success.
export async function finishSourceFreeObservations<Receipt extends object>(receipt: Receipt | undefined,
  primaryFailure: unknown, {close, saveObserved, saveFailed}: {
    close: () => unknown; saveObserved: (value: Receipt & {status: 'observed'; registryClosed: true}) => unknown;
    saveFailed: (failure: unknown) => unknown;
  }) {
  let failure = primaryFailure;
  try { await close(); }
  catch (error) {
    failure = failure === undefined ? error
      : new AggregateError([failure, error], 'Source-free acceptance and registry cleanup failed');
  }
  if (failure !== undefined) {
    try { await saveFailed(failure); }
    catch (error) { throw new AggregateError([failure, error], 'Source-free failure evidence could not be saved'); }
    throw failure;
  }
  assert(receipt, 'Completed source-free observations required');
  await saveObserved({...receipt, status: 'observed', registryClosed: true});
}

const unsupportedBindings = 'actql: The installed Native runtime does not implement the selected project bindings; no project files were created.\n';

async function unchangedDirectory(path: string) {
  const state = await lstat(path, {bigint: true});
  assert(state.isDirectory() && !state.isSymbolicLink());
  return {entries: (await readdir(path)).sort(), ...Object.fromEntries(
    (['dev', 'ino', 'mode', 'mtimeNs', 'ctimeNs'] as const).map(key => [key, String(state[key])]))};
}

export async function observeNativeResultByteRefusal({project, cli, assets, libraries, runtimeWire}:
  OperatorMaterials & ProjectCli) {
  const program = relationEqualityCapacityProgram(10000);
  const stage = program.stages[0]!;
  // The equal-key JOIN still reaches 10,000 matches. Keep the named Result
  // within its installed row allowance and exceed its separate wire budget.
  const source = (count: number) => ({...program, stages: [{...stage, steps: [...stage.steps,
    {as: 'bounded', from: 'matched', take: {offset: 0, count}},
    {as: 'payload', from: 'bounded', derive: {p: {literal: 'x'.repeat(128)}}},
  ], results: {rows: {from: 'payload', fields: ['k', 'v', 's', 'p']}}}]});
  const materials = {project, cli, assets, libraries, runtimeWire};
  await checkResultByteRefusal(materials, {resultPayloadBytes: 65_536, format: 'json',
    control: JSON.stringify(source(10)), oversized: JSON.stringify(source(800)), attempts: 3});
  const cell = (length: number) => `SELECT 42 AS id, '${'x'.repeat(length)}' AS note\n|> RESULT answer;`;
  await checkResultByteRefusal({...materials, project: project + '-cell'}, {resultPayloadBytes: 1024,
    format: 'aql', control: cell(10), oversized: cell(2048), attempts: 1});
}

async function checkResultByteRefusal({project, cli, assets, libraries, runtimeWire}: OperatorMaterials & ProjectCli,
  {resultPayloadBytes, format, control, oversized, attempts}: {
    resultPayloadBytes: number; format: 'json' | 'aql'; control: string; oversized: string; attempts: number;
  }) {
  const {configuration} = await prepareNativeNumericOperator({project, assets, libraries, runtimeWire,
    maxRows: 10_000, maxArtifactRows: 1_000, additionalResultNames: ['answer'], resultPayloadBytes});
  const command = (args: readonly string[], code = 0) => cli([...configuration, ...args], project, code);
  await command(['adopt', '--initialize-signing', '--json']);
  const file = `relation-equality-capacity.${format}`;
  const programPath = join(project, file);
  const resultDirectory = join(project, 'results');
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const databasePath = join(project, stateDirectory, journalDatabaseFile);
  const snapshot = async () => {
    const directory = await lstat(resultDirectory, {bigint: true});
    assert(directory.isDirectory());
    const entries = (await readdir(resultDirectory, {recursive: true})).sort();
    const contents = await Promise.all(entries.map(async entry => {
      const path = join(resultDirectory, entry);
      const state = await lstat(path);
      if (state.isDirectory()) return [entry, null];
      assert(state.isFile());
      return [entry, createHash('sha256').update(await readFile(path)).digest('hex')];
    }));
    const journal = new DatabaseSync(databasePath, {readOnly: true});
    try {
      const records = journal.prepare(`
        SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
        WHERE namespace IN ('public_index', 'committed_result', 'publication_payload',
          'publication_payload_allocation', 'publication_result_staging')
        ORDER BY namespace, record_key
      `).all();
      const capacity = journal.prepare(`
        SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' ORDER BY reservation_key
      `).all();
      assert(!records.some(row => row.namespace === 'publication_result_staging'));
      assert(!capacity.some(row => String(row.reservation_key).startsWith('stage-')));
      return {dev: directory.dev, ino: directory.ino, mode: directory.mode, contents, records, capacity};
    } finally {
      journal.close();
    }
  };
  const runProgram = ['run', file, '--format', format, '--json'];
  await writeFile(programPath, control);
  const published = JSON.parse((await command(runProgram)).stdout) as NativeRunState;
  assert.equal(published.status, 'succeeded');
  const before = await snapshot();
  const readRecords = () => nativeCapacityRunRecords(databasePath);
  await writeFile(programPath, oversized);
  for (let attempt = 1; attempt <= attempts; attempt++) {
    const records = readRecords();
    const refused = await command(runProgram, 1);
    const {code, message} = JSON.parse(refused.stderr) as {code: string; message: string};
    assert.equal(code, 'ACTQL_E_EXECUTION_LIMIT');
    const limit = /result_wire_bytes limit \(requested ([0-9]+) additional bytes, ([0-9]+) bytes available, limit ([0-9]+) bytes\)/u
      .exec(message);
    assert(limit, refused.stderr);
    assert.equal(Number(limit[3]), resultPayloadBytes);
    assert(Number(limit[1]) > Number(limit[2]));
    assert.match(message, /originalOperationAttemptId=cli-[a-f0-9]{64}/u);
    assert.doesNotMatch(message, /reconcile with lookup-request|do not resend/u);
    const failed = await assertNativeCapacityFailedRun(refused, 'ACTQL_E_EXECUTION_LIMIT', readRecords, records,
      runId => command(['status', runId, '--json']));
    assert(message.includes('originalSubmissionRequestId=' + failed.run_id));
    assert.equal(failed.terminal_error.message,
      `Result publication exceeded its byte limit of ${limit[3]}; requested ${limit[1]} with ${limit[2]} available.`);
    assert.deepEqual(await snapshot(), before, `Result byte-limit refusal ${attempt} must release private staging`);
  }
  await unlink(programPath);
}

async function requireAbsent(path: string) {
  try { await lstat(path); assert.fail(`Unexpected initialized target: ${path}`); }
  catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
}

// Query the actual installed implementation without creating a Project. A
// supported Mock reply is not Mock execution evidence for this source-free
// consumer. An unsupported reply still requires every original no-write case.
export async function observeNativeInitializationSupport({root, cli}: RootCli) {
  const queryParent = join(root, 'query-no-write');
  await mkdir(queryParent, {mode: 0o700});
  const queryBefore = await unchangedDirectory(queryParent);
  const configuration = join(queryParent, 'actql.config.json'), state = join(queryParent, 'state');
  await requireAbsent(configuration); await requireAbsent(state);
  const query = await cli(['--config', configuration, '--state-dir', state, 'project-init-support'], queryParent);
  assert.equal(query.code, 0); assert.equal(query.signal, null); assert.equal(query.stderr, '');
  await requireAbsent(configuration); await requireAbsent(state);
  const queryAfter = await unchangedDirectory(queryParent);
  assert.deepEqual(queryAfter, queryBefore);
  const support = parseProjectInitSupport(query.stdout);
  assert.ok(support);
  assert.equal(support.templates['source-free'], true);
  assert.equal(support.explicitHostDefault, 'source-free');
  const unsupported = (['deal-review-mock', 'churn-risk-mock'] as const).filter(template => !support.templates[template]);
  if (unsupported.length === 0) return {scope: 'mock-implementation-available-execution-unmeasured', support,
    query: {configuration, state, before: queryBefore, after: queryAfter}, cases: []};
  const cases = [];
  for (const template of unsupported) {
    const parent = join(root, `refused-${template}`), empty = join(parent, 'empty');
    await mkdir(parent, {mode: 0o700}); await mkdir(empty, {mode: 0o700});
    const originalParent = await unchangedDirectory(parent), originalEmpty = await unchangedDirectory(empty);
    assert.deepEqual(originalParent.entries, ['empty']); assert.deepEqual(originalEmpty.entries, []);
    for (const targetState of ['new', 'empty']) for (let iteration = 1; iteration <= 2; iteration++) {
      const target = join(parent, targetState);
      if (targetState === 'new') await requireAbsent(target);
      const result = await cli(['init', '--template', template, targetState], parent, 69);
      assert.equal(result.code, 69); assert.equal(result.signal, null);
      assert.equal(result.stdout, ''); assert.equal(result.stderr, unsupportedBindings);
      if (targetState === 'new') await requireAbsent(target);
      const retainedParent = await unchangedDirectory(parent), retainedEmpty = await unchangedDirectory(empty);
      assert.deepEqual(retainedParent, originalParent); assert.deepEqual(retainedEmpty, originalEmpty);
      cases.push({template, targetState, iteration, target,
        parentBefore: originalParent, parentAfter: retainedParent,
        emptyBefore: originalEmpty, emptyAfter: retainedEmpty, newTargetAbsent: true});
    }
  }
  return {scope: 'unsupported-mock-initialization-refusal-only', support,
    query: {configuration, state, before: queryBefore, after: queryAfter}, cases};
}

// Catalog metadata alone remains a Mock binding request. This control is a
// refusal before reading its absent inputs, not Mock execution acceptance.
export async function observeCatalogOnlyMockRefusal({root, cli}: RootCli) {
  const directory = join(root, 'refused-catalog-only');
  await mkdir(directory, {mode: 0o700});
  const configuration = join(directory, 'actql.config.json'), state = join(directory, 'state');
  const absent = [state, join(directory, 'never-opened.json'),
    join(directory, 'never-opened-connectors.json'), join(directory, 'never-read.aql')];
  await writeFile(configuration, JSON.stringify({version: 'actql-config/0.1',
    mock: {catalog: 'never-opened.json'}, connectors: 'never-opened-connectors.json'}) + '\n',
  {flag: 'wx', mode: 0o600});
  const retainedConfiguration = async () => {
    const metadata = await lstat(configuration, {bigint: true});
    assert(metadata.isFile() && !metadata.isSymbolicLink());
    return {sha256: createHash('sha256').update(await readFile(configuration)).digest('hex'),
      ...Object.fromEntries((['dev', 'ino', 'mode', 'size', 'mtimeNs', 'ctimeNs'] as const)
        .map(key => [key, String(metadata[key])]))};
  };
  const before = await unchangedDirectory(directory), configurationBefore = await retainedConfiguration();
  for (const path of absent) await requireAbsent(path);
  const result = await cli(['--config', configuration, '--state-dir', state, 'check', 'never-read.aql'], directory, 1);
  assert.equal(result.code, 1); assert.equal(result.signal, null); assert.equal(result.stdout, '');
  assert.equal(result.stderr, 'actql-native-client: LocalProjectBindingsUnavailable\n');
  for (const path of absent) await requireAbsent(path);
  const after = await unchangedDirectory(directory), configurationAfter = await retainedConfiguration();
  assert.deepEqual(after, before); assert.deepEqual(configurationAfter, configurationBefore);
  return {scope: 'catalog-only-mock-binding-refusal-only', configuration, state,
    before, after, configurationBefore, configurationAfter, absent};
}

export async function observeTimingEnabledPlainInitialization({root, cli, environment}: RootCli & WithEnvironment) {
  const original = environment.ACTQL_NATIVE_TIMINGS;
  let result;
  try {
    environment.ACTQL_NATIVE_TIMINGS = '1';
    result = await cli(['init', '--template', 'source-free', 'project'], root);
  } finally {
    if (original === undefined) delete environment.ACTQL_NATIVE_TIMINGS;
    else environment.ACTQL_NATIVE_TIMINGS = original;
  }
  assert.equal(result.code, 0); assert.equal(result.signal, null);
  assert.match(result.stdout, /^Local Host adopted; no Run has been admitted\.\nAccount: local-cli\nAdoption: sha256:[a-f0-9]{64}\n$/u);
  const diagnostics = result.stderr.trimEnd().split('\n').map(line => {
    const match = /^(ACTQL_NATIVE_(?:TIMINGS|PHASE|COUNTER|LAUNCHER_TIMINGS)) (\{.*\})$/u.exec(line);
    assert(match, `Unexpected timing-enabled initialization diagnostic: ${line}`);
    return {marker: match[1], value: JSON.parse(match[2]) as Record<string, unknown>};
  });
  const native = diagnostics.filter(value => value.marker === 'ACTQL_NATIVE_TIMINGS');
  const launcher = diagnostics.filter(value => value.marker === 'ACTQL_NATIVE_LAUNCHER_TIMINGS');
  assert.equal(native.length, 1); assert.equal(launcher.length, 1);
  assert.equal(native[0].value.origin, 'first_hook');
  assert.equal(native[0].value.child_process_counters, false);
  const pid = native[0].value.pid;
  assert(typeof pid === 'number' && Number.isSafeInteger(pid) && pid > 0);
  assert.equal(launcher[0].value.units, 'nanoseconds');
  for (const key of ['preparation', 'child', 'total']) {
    const elapsed = launcher[0].value[key];
    assert(typeof elapsed === 'number' && Number.isSafeInteger(elapsed) && elapsed >= 0);
  }
  return {scope: 'plain-initialization-with-diagnostics', diagnostics};
}

// A failed ordinary request is never retried. This independent actor uses the
// same verified installation with fresh project/home/state and one new request.
export async function observeFreshSubmissionFailureDiagnostic({root, cli, environment}: RootCli & WithEnvironment) {
  await mkdir(root, {mode: 0o700});
  const saved = Object.fromEntries(['HOME', 'TMPDIR', 'ACTQL_NATIVE_TIMINGS']
    .map(key => [key, environment[key]]));
  try {
    for (const name of ['home', 'tmp']) await mkdir(join(root, name), {mode: 0o700});
    environment.HOME = join(root, 'home'); environment.TMPDIR = join(root, 'tmp');
    environment.ACTQL_NATIVE_TIMINGS = '1';
    await cli(['init', '--template', 'source-free', 'project'], root);
    const result = await cli(['sql', 'SELECT 2 AS id', '--format', 'jsonl'], root);
    assert.deepEqual(result.stdout.trim().split('\n').map(line => JSON.parse(line) as unknown), [{id: 2}]);
    return {scope: 'fresh-submission-failure-diagnostic-only', newRequests: 1,
      commandSucceeded: true, ordinaryAcceptance: false};
  } finally {
    for (const [key, value] of Object.entries(saved)) {
      if (value === undefined) delete environment[key]; else environment[key] = value;
    }
  }
}

export async function preserveOrdinaryFailureWithDiagnostic(primary: unknown, diagnose: () => Promise<object>) {
  try {
    return {failure: primary, diagnostic: {status: 'observed', ...await diagnose()}};
  } catch (error) {
    return {failure: new AggregateError([primary, error],
      'Ordinary Local failure and independent diagnostic failure'),
    diagnostic: {status: 'failed', error: (error as Error).message}};
  }
}

// Scope only metadata selection around the existing installed ingress child.
// The File fixture further narrows forwarding to its original readonly-filter
// SQL child; ordinary Local controls continue to strip these flags.
export async function withInstalledFileCapacityObservations<Value>(environment: NodeJS.ProcessEnv, observe: () => Value | Promise<Value>) {
  const flags = ['ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS'];
  const original = flags.map(key => [key, environment[key]] as const);
  try {
    for (const key of flags) environment[key] = '1';
    return await observe();
  } finally {
    for (const [key, value] of original) {
      if (value === undefined) delete environment[key];
      else environment[key] = value;
    }
  }
}

export function nativeInstalledIngressSelection() {
  return ['./test-native-local-cli.test.mjs', './test-native-file-source-queries.test.mjs']
    .map(path => fileURLToPath(new URL(path, import.meta.url)));
}

async function observeInstalledSourceFree(input: string, observationPath: string,
  {requireModelTerminal, requireDependentModel}: ModelSelection) {
  const directory = resolve(input), manifest = await verifyNativeCliRelease(directory);
  const source = checkoutState(repository);
  assert(source.clean && source.revision === manifest.sourceSha, 'Exact clean fixed source required');
  const glibc = process.platform === 'linux' ? (process.report.getReport() as ProcessReport).header.glibcVersionRuntime : undefined;
  const platform = platformKey({platform: process.platform, arch: process.arch, glibc});
  const expected = manifest.artifacts.find(value => value.platform === platform);
  assert(expected?.localRuntime, 'Source-free installed acceptance requires a real Local runtime artifact');
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-source-free-install-',
    label: 'Native source-free Local external installation'});
  // The Native operator Home opens physical folders. An OS temporary-directory
  // alias such as macOS /var must not become part of that test Home.
  const root = await realpath(scratch.path);
  const prefix = join(root, 'global'), project = join(root, 'project');
  const records: RecordedCommand[] = [];
  const registry = await openReleaseTestRegistry([{directory, manifest}]);
  const env: NodeJS.ProcessEnv = {...process.env};
  for (const key of Object.keys(env)) if (/^npm_config_/iu.test(key) || /^(?:ACTQL_|DYLD_)/u.test(key) ||
    ['NODE_PATH', 'NODE_OPTIONS', 'LD_PRELOAD', 'LD_LIBRARY_PATH', 'MOON_HOME'].includes(key)) delete env[key];
  Object.assign(env, {HOME: join(root, 'home'), TMPDIR: join(root, 'tmp'),
    npm_config_registry: registry.url, npm_config_userconfig: join(root, 'npmrc'),
    npm_config_globalconfig: join(root, 'npmrc-global'), npm_config_cache: join(root, 'cache'),
    npm_config_proxy: '', npm_config_https_proxy: '', npm_config_update_notifier: 'false',
    NO_PROXY: '127.0.0.1,localhost'});
  const execute = promisify(execFile);
  async function run(command: string, args: readonly string[], cwd = root, expectedCode = 0): Promise<NativeReply> {
    const started = Date.now();
    const child = execute(command, args, {cwd, env, timeout: 180_000,
      killSignal: 'SIGKILL', maxBuffer: 8 * 1024 * 1024});
    let result: ChildResult;
    try {
      result = {...await child, code: 0, signal: null};
    } catch (error) {
      const failed = error as ChildFailure;
      result = {code: failed.code ?? null, signal: failed.signal ?? null,
        killed: failed.killed ?? false, stdout: failed.stdout ?? '', stderr: failed.stderr ?? ''};
    }
    const record: InstalledRecord = {command, args, cwd, pid: child.child.pid, elapsedMs: Date.now() - started, ...result};
    records.push(record);
    await writeFile(join(root, 'commands.json'), `${JSON.stringify(records, null, 2)}\n`);
    assert.equal(record.code, expectedCode, `${command}: ${record.code}/${record.signal}\n${record.stdout}\n${record.stderr}`);
    assert.equal(record.signal, null);
    return record as NativeReply;
  }
  const rows = (text: string) => text.trim().split('\n').map(line => JSON.parse(line) as unknown);
  let receipt: Record<string, unknown> | undefined;
  let failure: unknown, failureDiagnostic: unknown;
  let diagnoseFailure: (() => Promise<object>) | undefined;
  let runIngress: (() => Promise<void>) | undefined;
  let verifyInstalledOriginals: (() => Promise<void>) | undefined;
  try {
    for (const path of [prefix, env.HOME!, env.TMPDIR!, join(root, 'empty-path')]) await mkdir(path);
    await writeFile(join(root, 'npmrc'), `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
    await writeFile(join(root, 'npmrc-global'), '');
    await run('npm', ['install', '-g', '--prefix', prefix, '--ignore-scripts', '--no-audit', '--no-fund',
      `actql@${manifest.cohort.packageVersion}`]);
    const installed = join(prefix, 'lib/node_modules/actql'), launcher = join(prefix, 'bin/actql');
    assert.deepEqual((await readdir(join(installed, 'node_modules/@actql'))).sort(), [`cli-${platform}`]);
    const platformRoot = join(installed, 'node_modules/@actql', `cli-${platform}`);
    const artifact = JSON.parse(await readFile(join(platformRoot, 'artifact.json'), 'utf8')) as OriginalArtifact;
    assert.deepEqual(artifact, expected);
    const originalBinary = await readFile(join(platformRoot, 'bin/actql-native-client'));
    assert.equal(originalBinary.length, expected.binaryBytes);
    assert.equal(createHash('sha256').update(originalBinary).digest('hex'), expected.binarySha256);
    // Reuse this same installed cohort and its actual launcher/runtime. The
    // Remote-only CLI harness cannot supply the Local preparation constructor.
    const runtimeIdentity = {sourceSha: manifest.sourceSha, platform, localRuntimeSha256: artifact.localRuntime!.sha256};
    const localRuntime = admitInstalledLocalRuntime({root:platformRoot,metadata:artifact.localRuntime!,
      expected:runtimeIdentity});
    verifyInstalledOriginals = async () => {
      assert.deepEqual(await readFile(join(platformRoot, 'bin/actql-native-client')), originalBinary);
      assert.deepEqual(admitInstalledLocalRuntime({root: platformRoot, metadata: artifact.localRuntime!,
        expected: runtimeIdentity}), localRuntime);
      assert.deepEqual(checkoutState(repository), source);
    };
    const modelImage = localRuntime.libraries.find(item => item.role === 'model-http');
    assert(modelImage, 'Required installed Model HTTPS member is unavailable');
    runIngress=async()=>{
      env.ACTQL_TEST_NATIVE_CLIENT_LAUNCHER=launcher;
      env.ACTQL_TEST_NATIVE_CLIENT_BINARY=join(platformRoot,'bin/actql-native-client');
      for(const [role,key] of [['sqlite','ACTQL_TEST_NATIVE_SQLITE_LIBRARY'],
        ['crypto','ACTQL_TEST_NATIVE_CRYPTO_LIBRARY']]) {
        const library=localRuntime.libraries.find(value=>value.role===role);assert(library);
        env[key]=join(platformRoot,library.path);
      }
      const focused=new URL('./test-execution.mjs',import.meta.url).href;
      const files=nativeInstalledIngressSelection();
      await withInstalledFileCapacityObservations(env, () => run(process.execPath,['--input-type=module','-e',
        `import {runFocusedNodeTestFiles} from ${JSON.stringify(focused)};process.exitCode=runFocusedNodeTestFiles(${JSON.stringify(files)},{cwd:process.cwd(),requireAllPassed:true});`]));
    };
    // Node launches only the installed npm entry. Neither it nor the Native child
    // can discover a compiler, a repository executable, a provider or a Node Host.
    env.PATH = join(root, 'empty-path');
    const cli = (args: readonly string[], cwd = project, code = 0) => run(process.execPath, [launcher, ...args], cwd, code);
    // Observe the SAME required commands; never add another submission merely
    // to count work. Invalid-input controls retain their original failure path.
    const sourceFreeCli = (args: readonly string[], cwd = project, code = 0) => code === 0 && ['check', 'run', 'sql', 'result'].includes(args[0])
      ? observeNativeSourceFreeCommand({args, cwd, cli, environment: env}) : cli(args, cwd, code);
    const sourceFreeProgramRun = (file: string) => observeNativeSourceFreeCommand({
      args: ['run', file, '--format', 'json', '--json'], cwd: project, cli, environment: env, input: 'program',
    });
    // Bounded phase progress survives in the parent's captured output if its
    // enclosing watchdog expires. It is not a success or cleanup receipt.
    const phase = async <Value,>(name: string, observe: () => Value | Promise<Value>): Promise<Value> => {
      const started = performance.now();
      console.log(`Native source-free progress: ${name} started`);
      const value = await observe();
      console.log(`Native source-free progress: ${name} returned (${Math.round(performance.now() - started)}ms)`);
      return value;
    };
    diagnoseFailure = () => observeFreshSubmissionFailureDiagnostic({
      root: join(root, 'submission-failure-diagnostic'), cli, environment: env});
    assert.equal((await cli(['--version'], root)).stdout, `${manifest.cohort.packageVersion}\n`);
    await phase('Native default SQL and AQL tables and cold JSONL delivery', () =>
      observeNativeDefaultTables({root, cli}));
    const mockInitialization = await observeNativeInitializationSupport({root, cli});
    const catalogOnlyMockRefusal = await observeCatalogOnlyMockRefusal({root, cli});
    const plainInitialization = await observeTimingEnabledPlainInitialization({root, cli, environment: env});
    assert.equal(env.ACTQL_NATIVE_TIMINGS, undefined);
    assert.equal((JSON.parse(await readFile(join(project, 'actql.config.json'), 'utf8')) as {profile?: unknown}).profile, undefined);
    const namedResults = await phase('named-results', () => observeNativeNamedResults({root, cli: sourceFreeCli}));
    await phase('grouped-saved-files', () => observeNativeSavedFileGroup({
      project: join(root, 'named-results'), cli: sourceFreeCli,
      runId: namedResults.runId, results: namedResults.results,
    }));
    await phase('run-and-query-files', () => observeNativeRunAndQueryFileOutputs({root, cli}));
    await phase('Native and workerd VALUES derivation parity', () =>
      observeNativeWorkerdRelation({root, cli}, 'values-derive',
        valuesDeriveDocument, valuesDeriveRows, valuesDeriveLogicalResultCid));
    await phase('Native and workerd multi-task CROSS JOIN parity', () =>
      observeNativeWorkerdRelation({root, cli}, 'cross-join', crossJoinDocument, crossJoinRows, crossJoinLogicalResultCid));
    await phase('Native and workerd filtered, grouped equijoin parity', () =>
      observeNativeWorkerdRelation({root, cli}, 'grouped-join', groupedJoinDocument, groupedJoinRows, groupedJoinLogicalResultCid));
    const defaultNumeric = await phase('default-numeric', () => observeNativeDefaultNumericQueries({project, cli: sourceFreeCli}));
    const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
    const readCapacityRecords = () => nativeCapacityRunRecords(join(project, '.actql', stateDirectory, journalDatabaseFile));
    const capacityStatus = (runId: string) => cli(['status', runId, '--json']);
    await phase('Native byte refusal finishes cleanup before returning the original error', async () => {
      const file = 'capacity-cleanup.json';
      await writeFile(join(project, file), JSON.stringify(relationExecutionByteCapacityProgram()));
      const before = readCapacityRecords();
      const refused = await cli(['run', file, '--format', 'json', '--json'], project, 1);
      const {code, message} = JSON.parse(refused.stderr) as {code: string; message: string};
      assert.equal(code, 'ACTQL_E_EXECUTION_LIMIT');
      assert.match(message, /execution_bytes limit \(requested [0-9]+ additional bytes, [0-9]+ bytes available, limit 536870912 bytes\)/u);
      assert.match(message, /originalOperationAttemptId=cli-[a-f0-9]{64}/u);
      assert.match(message, /reconcile with lookup-request; do not resend this operation/u);
      await unlink(join(project, file));
      const failed = await assertNativeCapacityFailedRun(refused, 'ACTQL_E_EXECUTION_LIMIT',
        readCapacityRecords, before, capacityStatus);
      assert(message.includes('originalSubmissionRequestId=' + failed.run_id));
      assert.match(failed.terminal_error.message, /dimension=execution_bytes; .*policy=536870912;/u);
    });
    const defaultUnionMetadata = await phase('union-metadata', () => observeNativeDefaultUnionMetadata({root, cli: sourceFreeCli}));
    const defaultUnionRows = await phase('union-rows', () => observeNativeUnionRows({root, cli: sourceFreeCli}));
    await phase('Mock default Result capacity', () => observeNativeMockLargeDefaultResult({root, cli}));
    await phase('Native Mock INFER plans item capacity before dispatch and reopens the original Run',
      () => observeNativeMockInferItemCapacity({root, cli}));
    const fileSourceNumeric = await phase('file-numeric', () => observeNativeFileSourceNumeric({root, cli}));
    const fileTaskBoundary = await phase('file-task-boundary', () => observeNativeFileTaskBoundary({root, cli, environment: env}));
    await writeFile(join(project, 'query.sql'), 'SELECT 1 AS n\n');
    const help = (await cli(['--help'])).stdout;
    assert.match(help, /Usage: actql/u);
    assert.doesNotMatch(help, /actql-native-client/u);
    assert.match(help, /Validate a Program without reading business data/u);
    const checkText = (await cli(['check', 'query.sql', '--format', 'sql'])).stdout;
    assert.match(checkText, /Validation: Valid\nRunnable: yes/u);
    assert.doesNotMatch(checkText, /sha256:|"outcome"/u);
    const checked = JSON.parse((await sourceFreeCli(['check', 'query.sql', '--format', 'sql', '--json'])).stdout) as NativeCheck;
    assert.equal(checked.version, 'actql-check-outcome/0.1');
    assert.equal(checked.outcome, 'completed');
    assert.equal(checked.report.verdict, 'verified');
    assert.equal(checked.report.runnable.verdict, 'yes');
    const explained = JSON.parse((await cli(['explain', 'query.sql', '--format', 'sql', '--json'])).stdout) as NativePlanSummary;
    assert.equal(explained.version, 'actql-plan-view/0.1');
    const explainText = (await cli(['explain', 'query.sql', '--format', 'sql'])).stdout;
    assert.match(explainText, /Plan: [1-9][0-9]* logical steps/u);
    assert.match(explainText, /1\. values/u);
    assert.doesNotMatch(explainText, /sha256:/u);
    const explainDetail = (await cli(['explain', 'query.sql', '--format', 'sql', '--verbose'])).stdout;
    assert.match(explainDetail, /Compiled computation: "sha256:/u);
    const explainJsonVerbose = JSON.parse((await cli(['explain', 'query.sql', '--format', 'sql', '--json', '--verbose'])).stdout);
    assert.deepEqual(explainJsonVerbose, explained);

    assert.deepEqual(rows((await sourceFreeCli(['sql', 'SELECT 2 AS id', '--format', 'jsonl'])).stdout), [{id: 2}]);
    await phase('Native standard-memory SQL delivers 1000 rows without physical growth', async () => {
      const repeatedOnes = (count: number) => '[' + Array(count).fill('1').join(',') + ']';
      const sql = `SELECT a AS x FROM UNNEST(${repeatedOnes(10)}) AS a CROSS JOIN UNNEST(${repeatedOnes(100)}) AS b`;
      const reply = await sourceFreeCli(['sql', sql, '--format', 'jsonl']);
      assert.equal(reply.stdout, '{"x":1}\n'.repeat(1000));
      const counters = nativeLauncherEnvelope(reply.stderr, 'required').native.trimEnd().split('\n')
        .filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
        .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)) as WorkCounter);
      assert(counters.find(row => row.tag === 28)!.count > 0);
      assert.equal(counters.find(row => row.tag === 29)!.count, 0);
    });
    await phase('Native Local counts all and non-null rows across 5,000 grouped inputs', async () => {
      const file = 'grouped-count-index-capacity.json';
      const path = join(project, file);
      await writeFile(path, JSON.stringify(groupedCountCapacityProgram()));
      const accepted = JSON.parse((await sourceFreeProgramRun(file)).stdout) as NativeRunState;
      assert.equal(accepted.status, 'succeeded');
      await unlink(path);
      assert.deepEqual(rows((await sourceFreeCli(['result', accepted.run_id, '--format', 'jsonl'])).stdout),
        groupedCountCapacityRows);
    });
    await phase('Native JOIN uses byte capacity and honors authored output bounds', async () => {
      const programPath = join(project, 'relation-count-capacity.json');
      const writeProgram = (program: ReturnType<typeof relationCountCapacityProgram> |
        ReturnType<typeof relationExecutionByteCapacityProgram>) =>
        writeFile(programPath, JSON.stringify(program));
      const runArgs = ['run', 'relation-count-capacity.json', '--format', 'json', '--json'];
      await writeProgram(relationCountCapacityProgram(1));
      const accepted = JSON.parse((await sourceFreeProgramRun('relation-count-capacity.json')).stdout) as NativeRunState;
      assert.equal(accepted.status, 'succeeded');
      assert.deepEqual(rows((await sourceFreeCli(['result', accepted.run_id, '--format', 'jsonl'])).stdout),
        [{payload: 'x'}]);
      for (const [program, terminalCode, terminalMessage] of [
        [relationExecutionByteCapacityProgram(), 'ACTQL_E_EXECUTION_LIMIT', /dimension=execution_bytes; .*policy=536870912;/u],
        [relationCountCapacityProgram(1, 1000), 'ACTQL_E_UNPUBLISHED_RUN', /Run ended before publication: cause=rows\.row_limit\.$/u],
      ] as const) {
        await writeProgram(program);
        const before = readCapacityRecords();
        const refused = await cli(runArgs, project, 1);
        assert.equal(JSON.parse(refused.stderr).code, 'ACTQL_E_EXECUTION_LIMIT');
        const failed = await assertNativeCapacityFailedRun(refused, terminalCode,
          readCapacityRecords, before, capacityStatus);
        assert.match(failed.terminal_error.message, terminalMessage);
      }
      await unlink(programPath);
    });
    const state = await phase('Native Local can reopen the saved execution attempt for a single-row SQL Run', async () => {
      const state = JSON.parse((await sourceFreeCli(['run', 'query.sql', '--format', 'sql', '--json'])).stdout) as NativeRunState;
      assert.equal(state.version, 'actql-run-state/0.1');
      assert.equal(state.status, 'succeeded');
      assert.equal(typeof state.run_id, 'string'); assert(state.run_id.length > 0);
      // Subsequent processes must use retained Run/Result originals, not reexecute
      // the now-absent source file or manufacture a fresh successful Run.
      await unlink(join(project, 'query.sql'));
      const savedExplain = (await cli(['explain', '--run', state.run_id])).stdout;
      assert.match(savedExplain, /ActQL EXPLAIN · saved Run/u);
      assert.match(savedExplain, /Plan: [1-9][0-9]* logical steps/u);
      assert.doesNotMatch(savedExplain, /Compiled computation:|Logical map:/u);
      const savedDetail = (await cli(['explain', '--run', state.run_id, '--verbose'])).stdout;
      assert.match(savedDetail, /Compiled computation: "sha256:/u);
      const savedJson = JSON.parse((await cli(['explain', '--run', state.run_id, '--json'])).stdout) as NativePlanSummary;
      const savedJsonVerbose = JSON.parse((await cli(['explain', '--run', state.run_id, '--json', '--verbose'])).stdout);
      assert.equal(savedJson.version, 'actql-run-plan-view/0.1');
      assert.ok(validWireRunPlanViewShape(savedJson));
      assert.ok(savedJson.execution_attempts);
      assert.equal(savedJson.execution_attempts.length, 1);
      const originalSteps = new Set(savedJson.plan_view.logical_map.steps.map(step => step.step_id));
      assert.ok(savedJson.execution_attempts.some(attempt => attempt.logical_step_ids.some(id => originalSteps.has(id))));
      assert.ok(savedJson.execution_attempts.every(attempt => attempt.site === 'local' &&
        attempt.candidates.filter(value => value.state === 'selected').length === 1));
      assert.deepEqual(savedJsonVerbose, savedJson);
      return state;
    });
    await writeFile(join(project, 'invalid.sql'), 'SELECT\r)');
    const invalidCheck = await cli(['check', 'invalid.sql', '--format', 'sql'], project, 1);
    assert.match(invalidCheck.stdout, /Validation: Invalid\nRunnable: no/u);
    assert.match(invalidCheck.stdout, /query_syntax_invalid: The query syntax is invalid\./u);
    assert.match(invalidCheck.stdout, /At source: line 2, byte 1/u);

    for (let count = 0; count < 2; count++) {
      const saved = JSON.parse((await cli(['status', state.run_id, '--json'])).stdout) as NativeRunState;
      assert.equal(saved.run_id, state.run_id); assert.equal(saved.status, 'succeeded');
      assert.deepEqual(rows((await sourceFreeCli(['result', state.run_id, '--format', 'jsonl'])).stdout), [{n: 1}]);
    }
    await cli(['result', state.run_id, '--format', 'jsonl', '--output', 'saved.jsonl']);
    assert.deepEqual(rows(await readFile(join(project, 'saved.jsonl'), 'utf8')), [{n: 1}]);
    const installedAssets: Record<string, string> = {};
    for (const asset of localRuntime.assets) {
      installedAssets[asset.role] = await readFile(join(platformRoot, asset.path), 'utf8');
    }
    const numericAssets = installedAssets as OperatorAssets;
    const installedLibraries = Object.fromEntries(localRuntime.libraries.map(item =>
      [item.role, join(platformRoot, item.path)]));
    const numericLibraries = installedLibraries as Record<string, string> & {sqlite: string; crypto: string};
    const runtimeWire = await readFile(join(platformRoot, artifact.localRuntime!.path), 'utf8');
    await phase('Native explicit analytic input quota saves the returned failure', async () => {
      const quotaProject = join(root, 'analytic-explicit-quota');
      const {configuration} = await prepareNativeNumericOperator({
        project: quotaProject, assets: numericAssets, libraries: numericLibraries, runtimeWire,
        maxRows: 16, includeSqlResult: true, capacity: explicitAnalyticCapacity,
      });
      const command = (args: readonly string[], code = 0) => cli([...configuration, ...args], quotaProject, code);
      await command(['adopt', '--initialize-signing', '--json']);
      const {name, text, terminal, resultNames} = analyticInputQuotaFailure;
      const file = name + '.sql';
      await writeFile(join(quotaProject, file), text);
      const readRecords = () => nativeCapacityRunRecords(join(quotaProject, stateDirectory, journalDatabaseFile));
      const before = readRecords();
      const refused = await command(['run', file, '--format', 'sql', '--json'], 1);
      const failed = await assertNativeCapacityFailedRun(refused, terminal.code, readRecords,
        before, runId => command(['status', runId, '--json']), resultNames[0]);
      assert.ok(failed.terminal_error.message.includes(terminal.cause));
    });
    await phase('Native packaged ARRAY_AGG returns 1,001 items on the original cold Run', async () => {
      const configuredProject = join(root, 'array-packaged-capacity');
      await cli(['init', '--template', 'source-free', configuredProject], root);
      const command = (args: readonly string[]) => cli(args, configuredProject);
      const {name, text, expected, resultName} = aggregateArrayCapacitySuccess;
      const file = name + '.json';
      await writeFile(join(configuredProject, file), text);
      const state = JSON.parse((await command(['run', file, '--format', 'json', '--json'])).stdout) as NativeRunState;
      assert.equal(state.status, 'succeeded');
      const database = join(configuredProject, '.actql', stateDirectory, journalDatabaseFile);
      const before = nativeCapacityRunRecords(database);
      await unlink(join(configuredProject, file));
      const found = JSON.parse((await command(['status', state.run_id, '--json'])).stdout) as NativeRunState;
      assert.equal(found.run_id, state.run_id);
      assert.equal(found.status, 'succeeded');
      assert.equal(found.control?.physical_stop, 'confirmed');
      const result = await command(['result', state.run_id, '--result', resultName, '--format', 'jsonl']);
      assert.deepEqual(rows(result.stdout), expected);
      const committedWork = (entries: ReturnType<typeof nativeCapacityRunRecords>) =>
        entries.filter(item => item.namespace !== 'client_submitted_intents');
      assert.deepEqual(committedWork(nativeCapacityRunRecords(database)), committedWork(before));
    });
    await phase('Native explicit ARRAY_AGG item quota saves the returned failure', async () => {
      const configuredProject = join(root, 'array-explicit-quota');
      const {configuration} = await prepareNativeNumericOperator({
        project: configuredProject, assets: numericAssets, libraries: numericLibraries, runtimeWire,
        maxRows: 1001, capacity: explicitAggregateArrayCapacity,
      });
      const command = (args: readonly string[], code = 0) => cli([...configuration, ...args], configuredProject, code);
      await command(['adopt', '--initialize-signing', '--json']);
      const {name, text, terminal, resultNames: [resultName]} = aggregateArrayCapacityFailure;
      const file = name + '.json';
      await writeFile(join(configuredProject, file), text);
      const readRecords = () => nativeCapacityRunRecords(join(configuredProject, stateDirectory, journalDatabaseFile));
      const before = readRecords();
      const refused = await command(['run', file, '--format', 'json', '--json'], 1);
      const failed = await assertNativeCapacityFailedRun(refused, terminal.code, readRecords,
        before, runId => command(['status', runId, '--json']), resultName);
      assert.ok(failed.terminal_error.message.includes(terminal.cause));
    });
    await phase('Native Local equal-key JOIN reports the configured Result byte limit and leaves no partial payload',
      () => observeNativeResultByteRefusal({project: join(root, 'relation-result-byte-refusal'), cli,
        assets: numericAssets, libraries: numericLibraries, runtimeWire}));
    await phase('Native Local equal-key JOIN publishes 10,000 rows and reaches its 50,000th match with a 16 MiB Result limit',
      async () => {
        const project = join(root, 'relation-equality-capacity');
        const {configuration} = await prepareNativeNumericOperator({project, assets: numericAssets,
          libraries: numericLibraries, runtimeWire, maxRows: 50000, maxArtifactRows: null, additionalResultNames: ['answer']});
        const configuredCli: Cli = (args, cwd) => cli([...configuration, ...args], cwd);
        await configuredCli(['adopt', '--initialize-signing', '--json'], project);
        const file = 'relation-equality-capacity.json';
        const programPath = join(project, file);
        for (const count of [10000, 50000] as const) {
          await writeFile(programPath, JSON.stringify(relationEqualityCapacityProgram(count)));
          const run = await observeNativeSourceFreeCommand({args: ['run', file, '--format', 'json', '--json'],
            cwd: project, cli: configuredCli, environment: env, input: 'program'});
          const accepted = JSON.parse(run.stdout) as NativeRunState;
          assert.equal(accepted.status, 'succeeded');
          await unlink(programPath);
          const result = await observeNativeSourceFreeCommand({args: ['result', accepted.run_id, '--format', 'jsonl'],
            cwd: project, cli: configuredCli, environment: env});
          assertRelationEqualityRows(rows(result.stdout), count);
        }
      });
    await phase('Native Named Result publishes all 1001 rows without an artifact row policy', async () => {
      const project = join(root, 'named-result-with-byte-policy');
      const {configuration} = await prepareNativeNumericOperator({project, assets: numericAssets,
        libraries: numericLibraries, runtimeWire, maxRows: 1001, maxArtifactRows: null});
      const command = (args: readonly string[]) => cli([...configuration, ...args], project);
      await command(['adopt', '--initialize-signing', '--json']);
      const expected = Array.from({length: 1001}, (_, n) => ({n}));
      const source = {version: 'actql/0.1', id: 'named-result-with-byte-policy',
        stages: [{id: 'main', inputs: {}, steps: [{as: 'v', values: {
          schema: {n: {type: 'number', nullable: false}}, rows: expected,
        }}], results: {rows: {from: 'v', fields: ['n']}}}],
        results: {answer0: {from: {stage: 'main', result: 'rows'}}}};
      await writeFile(join(project, 'values.json'), JSON.stringify(source));
      const runState = JSON.parse((await command(['run', 'values.json', '--format', 'json', '--json'])).stdout) as NativeRunState;
      assert.equal(runState.status, 'succeeded');
      const result = await command(['result', runState.run_id, '--format', 'jsonl']);
      assert.deepEqual(rows(result.stdout), expected);
    });
    const platformFacts = platform === 'darwin-arm64'
      ? {macOS: (await execute('/usr/bin/sw_vers', ['-productVersion'], {timeout: 5000})).stdout.trim()}
      : {glibc};
    const environment = installedLocalRuntimeEnvironment({root: platformRoot, expected: runtimeIdentity,
      metadata: artifact.localRuntime!, platformFacts, environment: {
        HOME: env.HOME, TMPDIR: env.TMPDIR, PATH: env.PATH,
        ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1',
      }});
    const binary = join(platformRoot, 'bin/actql-native-client');
    const savedArrow = await phase('Native saved Result delivers Arrow IPC without another physical generation', () =>
      observeNativeSavedArrow({project: join(root, 'saved-arrow'), assets: numericAssets,
        libraries: numericLibraries, runtimeWire, cli, readArrow: async (args, cwd) => {
          const result = await execute(process.execPath, [launcher, ...args], {
            cwd, env, encoding: 'buffer', timeout: 90_000, maxBuffer: 65_536,
          });
          return result.stdout;
        }}));
    const terminalContent = await phase('terminal-content', async () => observeNativeTerminalContent({
      project: join(root, 'terminal-content'), binary, environment, assets: numericAssets,
      libraries: numericLibraries, runtimeWire, records,
    }));
    const controlledModel = await phase('controlled-model', async () => {
      const installedModel = {
        binary, modelImage, environment,
        runtimeSha256: artifact.localRuntime!.sha256, assets: numericAssets, records,
        prepareProject: (project: string, additionalResultNames: readonly string[] = []) => prepareNativeNumericOperator({project, assets: numericAssets,
          libraries: numericLibraries, runtimeWire, maxRows: 16, additionalResultNames: ['answer', ...additionalResultNames]}),
      };
      const standalone = await observeInstalledModel({...installedModel, root: join(root, 'controlled-model'),
        referenceControl: requireModelTerminal});
      const joined = await observeInstalledModel({...installedModel, root: join(root, 'controlled-model-joined'),
        joinedFile: true});
      const named = await observeInstalledModel({...installedModel, root: join(root, 'controlled-model-named-results'),
        joinedFile: true, includeReview: true, prepareProject: project => installedModel.prepareProject(project, ['review'])});
      const fileEffect = await observeInstalledModel({...installedModel,
        root: join(root, 'controlled-file-model-effect'), fileModelEffect: true,
        prepareProject: project => prepareNativeNumericOperator({project, assets: numericAssets,
          libraries: numericLibraries, runtimeWire, maxRows: 100}),
      });
      const terminal = [];
      const credentialRefusal = requireModelTerminal ? await observeInstalledModel({...installedModel,
        root: join(root, 'controlled-model-missing-credential-value'), missingCredentialValue: true}) : undefined;
      const fileEffectCredentialRefusal = requireModelTerminal ? await observeInstalledModel({...installedModel,
        root: join(root, 'controlled-file-effect-missing-credential-value'),
        fileModelEffect: true, missingCredentialValue: true,
        prepareProject: project => prepareNativeNumericOperator({project, assets: numericAssets,
          libraries: numericLibraries, runtimeWire, maxRows: 100}),
      }) : undefined;
      if (requireModelTerminal) {
        for (const scenario of nativeModelTerminalCases) {
          terminal.push(await observeInstalledModel({...installedModel,
            root: join(root, `controlled-model-terminal-${scenario.status}`), terminal: scenario}));
        }
      }
      const fileEffectTerminal = requireModelTerminal ? await observeInstalledModel({...installedModel,
        root: join(root, 'controlled-file-model-effect-terminal'), fileModelEffect: true,
        terminal: {...nativeModelTerminalCases[0], items: 1},
        prepareProject: project => prepareNativeNumericOperator({project, assets: numericAssets,
          libraries: numericLibraries, runtimeWire, maxRows: 100}),
      }) : undefined;
      const dependent = [];
      const standardProviderFailures = [];
      const standardProviders = requireDependentModel ?
        await observeInstalledModel({...installedModel, root: join(root, 'controlled-standard-providers'),
          joinedFile: true, standardProviderPair: true}) : undefined;
      const standardDecision = requireDependentModel ?
        await observeInstalledModel({...installedModel, root: join(root, 'controlled-jev-completed'),
          standardApiMode: 'typesafe-decision'}) : undefined;
      const standardResponses = requireDependentModel ?
        await observeInstalledModel({...installedModel, root: join(root, 'controlled-responses-completed'),
          dependent: 'completed', standardApiMode: 'responses'}) : undefined;
      if (requireDependentModel) {
        for (const mode of ['completed', 'rate-limited', 'lost-reply'] as const) {
          dependent.push(await observeInstalledModel({...installedModel,
            root: join(root, `controlled-dependency-${mode}`), dependent: mode}));
        }
        for (const standardApiMode of nativeStandardModelApiModes) {
          standardProviderFailures.push(await observeInstalledModel({...installedModel,
            root: join(root, `controlled-${standardApiMode}-lost-reply`), dependent: 'lost-reply', standardApiMode}));
          for (const scenario of nativeModelTerminalCases.filter(({status}) => status === 429 || status === 503)) {
            standardProviderFailures.push(await observeInstalledModel({...installedModel,
              root: join(root, `controlled-${standardApiMode}-${scenario.status}`), terminal: scenario, standardApiMode}));
          }
        }
      }
      const standardProviderMismatch = requireDependentModel ?
        await observeInstalledModel({...installedModel, root: join(root, 'controlled-provider-kind-mismatch'),
          standardApiMode: 'anthropic-messages', mismatchedProviderKind: true}) : undefined;
      const queryEndpointRefusal = requireDependentModel ?
        await observeInstalledModel({...installedModel, root: join(root, 'controlled-query-endpoint-refusal'),
          queryEndpoint: true}) : undefined;
      return {...standalone, joined, named, fileEffect,
        ...(requireModelTerminal ? {terminal, fileEffectTerminal, credentialRefusal, fileEffectCredentialRefusal} : {}),
        ...(requireDependentModel ? {dependent, standardProviders, standardResponses, standardDecision, standardProviderFailures,
          standardProviderMismatch, queryEndpointRefusal} : {})};
    });
    const journalExhaustion = await phase('journal-exhaustion', async () => observeNativeJournalExhaustion({project: join(root, 'journal-exhaustion'),
      cli, assets: numericAssets, libraries: numericLibraries, environment: env, runtimeWire}));
    const inlineValuesJournal = await phase('Native inline VALUES retains and reopens a submission above 262144 bytes', () =>
      observeNativeInlineValuesJournalCapacity({project: join(root, 'inline-values-journal'), cli,
        assets: numericAssets, libraries: numericLibraries, runtimeWire}));
    const sealedResults = [];
    for (const entry of sealedResultCases) {
      sealedResults.push(await phase(`sealed-result-${entry.id}`, () => observeNativeSealedResult({
        project: join(root, `sealed-result-${entry.id}`), cli, assets: numericAssets,
        libraries: numericLibraries, runtimeWire, entry,
      })));
    }
    const numericScale = await phase('numeric-scale', async () => observeNativeNumericOperatorScale({project: join(root, 'numeric-operator'),
      cli, assets: numericAssets, libraries: numericLibraries, runtimeWire}));
    const resourceShapes = await phase('resource-shapes', async () => observeNativeResourceOperatorShapes({project: join(root, 'resource-operator'),
      cli, assets: numericAssets, libraries: numericLibraries, runtimeWire}));
    receipt = {version: 'actql-native-cli-install-acceptance/0.1', scope: 'source-free-local',
      cliSourceSha: manifest.sourceSha, platform, node: process.version, glibc: glibc ?? null,
      artifact, scriptSha256: createHash('sha256').update(await readFile(fileURLToPath(import.meta.url))).digest('hex'),
      cliPackages: manifest.packages.map(({name, version, sha256}) => ({name, version, sha256})),
      registry: 'private-loopback-fixed-RC', registryRequests: registry.requested,
      mockInitialization, catalogOnlyMockRefusal, plainInitialization, defaultNumeric, defaultUnionMetadata, defaultUnionRows, fileSourceNumeric, fileTaskBoundary,
      controlledModel, terminalContent, savedArrow, namedResults, journalExhaustion, inlineValuesJournal, sealedResults, numericScale, resourceShapes,
      sourceFreeWork: records.filter(record => record.sourceFreeWork).map(record => record.sourceFreeWork),
      publicRegistryPublication: 'not-tested', records,
      unverified: ['Mock or live Connector bindings',
        requireModelTerminal ? 'Model Outcomes and live service' : 'Model failure matrix and live service',
        requireDependentModel ? 'Other Model transport loss cases' : 'Model transport loss',
        'Effect approval', 'other platforms']};
  } catch (error) {
    failure = error;
    if (diagnoseFailure && /LocalSubmissionAcceptanceUnknown/u.test((error as Error).message)) {
      const observed = await preserveOrdinaryFailureWithDiagnostic(error, diagnoseFailure);
      failure = observed.failure; failureDiagnostic = observed.diagnostic;
    }
  }
  // Independent Local controls share only the verified installed cohort. A
  // business-case failure cannot hide their result, and either failure rejects
  // the consumer before its existing registry/physical cleanup certification.
  if(runIngress) {
    try {await runIngress();}
    catch(error) {failure=failure===undefined?error:
      new AggregateError([failure,error],'Installed Local execution and ingress failed');}
  }
  // The original before/after fences cover both independent case groups,
  // including their failure continuations, before any observation is accepted.
  if(verifyInstalledOriginals) {
    try {await verifyInstalledOriginals();}
    catch(error) {failure=failure===undefined?error:
      new AggregateError([failure,error],'Installed Local cases and original correspondence failed');}
  }
  await finishSourceFreeObservations(receipt, failure, {
    close: () => registry.close(),
    saveObserved: value => writeFile(observationPath,
      `${JSON.stringify({...value, consumer: root}, null, 2)}\n`, {flag: 'wx'}),
    saveFailed: error => writeFile(join(directory, `source-free-install-failed-${platform}-${Date.now()}.json`),
      `${JSON.stringify({version: 'actql-native-cli-install-acceptance/0.1', scope: 'source-free-local',
        cliSourceSha: manifest.sourceSha, platform, status: 'failed', error: (error as Error).message,
        failures: (error instanceof AggregateError ? error.errors : [error]).map(value => (value as Error).message),
        consumer: root, records, failureDiagnostic}, null, 2)}\n`, {flag: 'wx'}),
  });
  scratch.passed();
}

// This parent has no owned-scratch exit handler. An observed receipt is not
// acceptance: the real child's exit status and original directory absence are
// both required. Tests exercise this same boundary with real child cleanup.
export async function runCleanupConditionedConsumer({command, args, observationPath,
  receiptPath, failurePath, expected, env = process.env, timeout = 600_000}: CleanupConsumer) {
  let child: ChildResult;
  let observation: ProvisionalObservation | undefined;
  let failure: unknown;
  try {
    child = {...await promisify(execFile)(command, args, {env, timeout,
      killSignal: 'SIGKILL', maxBuffer: 8 * 1024 * 1024}), code: 0, signal: null};
  } catch (error) {
    failure = error;
    const failed = error as ChildFailure;
    child = {code: failed.code ?? null, signal: failed.signal ?? null,
      stdout: failed.stdout ?? '', stderr: failed.stderr ?? ''};
  }
  try {
    observation = JSON.parse(await readFile(observationPath, 'utf8')) as ProvisionalObservation;
    if (failure === undefined) {
      assert.equal(observation.status, 'observed');
      assert.equal(observation.registryClosed, true);
      for (const [key, value] of Object.entries(expected)) assert.deepEqual(observation[key], value);
      assert(isAbsolute(observation.consumer), 'Original consumer directory required');
      try {
        await lstat(observation.consumer);
        assert.fail('Consumer scratch remains after child exit');
      } catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
      // Remove provisional DATA before writing success, so no later cleanup
      // obligation can retroactively turn this receipt into a false pass.
      await unlink(observationPath);
    }
  } catch (error) {failure ??= error;}
  if (failure !== undefined) {
    await writeFile(failurePath, `${JSON.stringify({...expected, status: 'failed',
      error: (failure as Error).message, child, consumer: observation?.consumer,
      records: observation?.records}, null, 2)}\n`, {flag: 'wx'});
    throw failure;
  }
  const receipt = {...observation, status: 'passed', scratchRemoved: true, consumerProcess: child};
  await writeFile(receiptPath, `${JSON.stringify(receipt, null, 2)}\n`, {flag: 'wx'});
  return receipt;
}

export async function acceptInstalledSourceFree(input: string,
  {requireModelTerminal = false, requireDependentModel = false} = {}) {
  const directory = resolve(input), manifest = await verifyNativeCliRelease(directory);
  const source = checkoutState(repository);
  assert(source.clean && source.revision === manifest.sourceSha, 'Exact clean fixed source required');
  const glibc = process.platform === 'linux' ? (process.report.getReport() as ProcessReport).header.glibcVersionRuntime : undefined;
  const platform = platformKey({platform: process.platform, arch: process.arch, glibc});
  const artifact = manifest.artifacts.find(value => value.platform === platform);
  assert(artifact?.localRuntime, 'Source-free installed acceptance requires a real Local runtime artifact');
  const stamp = `${platform}-${Date.now()}-${randomUUID()}`;
  const observationPath = join(directory, `source-free-observed-${stamp}.json`);
  const receiptPath = join(directory, `source-free-install-${stamp}.json`);
  await runCleanupConditionedConsumer({command: process.execPath,
    args: [fileURLToPath(import.meta.url), '--consumer', directory, observationPath,
      ...(requireModelTerminal ? ['--require-model-terminal'] : []),
      ...(requireDependentModel ? ['--require-dependent-model'] : [])],
    // This encloses the expanded serial functional suite, including its
    // installation and ingress controls. Individual commands retain 180s.
    // It does not change the separate Native approval performance criteria.
    timeout: 1_200_000,
    observationPath, receiptPath, failurePath: join(directory, `source-free-install-failed-${stamp}.json`),
    expected: {version: 'actql-native-cli-install-acceptance/0.1', scope: 'source-free-local',
      cliSourceSha: manifest.sourceSha, platform, artifact,
      scriptSha256: createHash('sha256').update(await readFile(fileURLToPath(import.meta.url))).digest('hex')}});
  console.log(`Installed Native source-free Local passed: ${receiptPath}`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const arguments_ = process.argv.slice(2);
  const selected = {requireModelTerminal: false, requireDependentModel: false};
  while (['--require-model-terminal', '--require-dependent-model'].includes(arguments_.at(-1) ?? '')) {
    const name = arguments_.pop() === '--require-model-terminal' ? 'requireModelTerminal' : 'requireDependentModel';
    assert.equal(selected[name], false, 'Repeated installed Model qualification flag');
    selected[name] = true;
  }
  const [first, ...rest] = arguments_;
  if (first === '--consumer') {
    assert(rest.length === 2 && isAbsolute(rest[1]), 'Explicit private consumer observation path required');
    await observeInstalledSourceFree(rest[0], rest[1], selected);
  } else if (first === '--wide-result-capacity') {
    assert(!selected.requireModelTerminal && !selected.requireDependentModel && rest.length === 4,
      'usage: test-native-cli-source-free-install.mjs --wide-result-capacity <installed-node-consumer> <installed-native-platform> <source-sha> <new-output>');
    const {acceptInstalledWideResult} = await import('./fixtures/native-wide-result-capacity.mjs');
    await acceptInstalledWideResult(rest[0], rest[1], rest[2], rest[3]);
  } else {
    assert(first && rest.length === 0,
      'usage: test-native-cli-source-free-install.mjs <fixed-CLI-RC> [--require-model-terminal] [--require-dependent-model]');
    await acceptInstalledSourceFree(first, selected);
  }
}
