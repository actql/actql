import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {readFile, unlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {ClientHostOperation} from '../packages/client-wire/client-host.generated.js';
import {nativeFirstClosePid, nativeLauncherEnvelope} from './native-cli-mock-scenario.mjs';
import {compareOrdinaryReportedRows, compareVerifiedLargeResult} from './ordinary-parity-cases.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {currentnessSelectOne, currentnessSelectOneRow, requireOrdinaryCheckRefusal, type Workload, type WorkloadObservation}
  from './ordinary-parity-workloads.mjs';

type Command = Awaited<ReturnType<typeof runNativeInstallCommand>>;
type NativeClientCommand = Readonly<{
  operation: ClientHostOperation | null;
  kind: 'lifecycle' | 'selected-client-operation' | 'composite';
  operationCounters: null;
}>;

const clientCommand = {
  init: {operation: null, kind: 'lifecycle', operationCounters: null},
  check: {operation: 'check', kind: 'selected-client-operation', operationCounters: null},
  run: {operation: null, kind: 'composite', operationCounters: null},
  result: {operation: 'read', kind: 'selected-client-operation', operationCounters: null},
} as const satisfies Record<string, NativeClientCommand>;

export function describeNativeClientCommand(argv: readonly string[]): NativeClientCommand {
  const verb = argv[0];
  assert(verb !== undefined && Object.hasOwn(clientCommand, verb), 'Unclassified ordinary Native command');
  return clientCommand[verb as keyof typeof clientCommand];
}
type Operation = {label: string; argv: string[]; clientCommand: NativeClientCommand;
  code: Command['code']; signal: Command['signal']; launcherPid: number | null;
  nativePid: number | null; firstClose: boolean | null; startedAt: string; endedAt: string;
  counters: ReturnType<typeof readNativeWorkloadCounters> | null; counterFailure?: string;
  stdout: {path: string; sha256: string}; stderr: {path: string; sha256: string}};
type PublishedResult = {run_id: string; receipt: {result_name: string; result_manifest_cid: string; run_definition_cid: string;
  result_artifact_cid: string; result_delivery_receipt_cid: string; delivered_byte_count: number; delivered_sha256: string}};
type RunState = {run_id: string; status: string; result_availability: Record<string, {state: string}>};
type Run = RunState | {run: RunState; deliveries: PublishedResult[]};

const sha = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');

type NativeCounter = {tag: number; name: string; count: number};
type NativePhase = {tag: number; name: string; begins: number; ends: number; active: number; unmatched_end: number;
  sql_prepares: number; current_calls: number};
const isCount = (value: unknown): value is number =>
  typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 && !Object.is(value, -0);

export function readNativeWorkloadCounters(stderr: string, launcherPid: number | null) {
  const nativePid = nativeFirstClosePid(stderr);
  assert(isCount(launcherPid) && launcherPid > 0 && nativePid !== launcherPid, 'Missing distinct Native process identity');
  const lines = nativeLauncherEnvelope(stderr, 'required').native.split('\n');
  function rows<Row>(prefix: string): Row[] {
    return lines.filter(line => line.startsWith(prefix)).map(line => JSON.parse(line.slice(prefix.length)) as Row);
  }
  const [metadata] = rows<{clock_current: boolean; nested_inclusive: boolean; child_process_counters: boolean;
    counter_slots: number; phase_slots: number}>('ACTQL_NATIVE_TIMINGS ');
  assert(metadata?.clock_current === true && metadata.nested_inclusive === true && metadata.child_process_counters === false);
  assert.equal(metadata.counter_slots, 70, 'Unsupported Native counter layout');
  assert.equal(metadata.phase_slots, 39, 'Unsupported Native phase layout');
  const counters = rows<NativeCounter>('ACTQL_NATIVE_COUNTER ');
  const phases = rows<NativePhase>('ACTQL_NATIVE_PHASE ');
  assert(counters.length === metadata.counter_slots &&
    counters.every((row, index) => row.tag === index && isCount(row.count)), 'Incomplete Native counter tape');
  assert(phases.length === metadata.phase_slots && phases.every((row, index) =>
    row.tag === index && typeof row.name === 'string' && isCount(row.begins) && row.begins === row.ends &&
    row.active === 0 && row.unmatched_end === 0 && isCount(row.sql_prepares) && isCount(row.current_calls)),
  'Incomplete Native phase tape');
  function count(tag: number, name: string): number {
    const row = counters[tag];
    assert(row?.name === name, 'Native counter tag changed');
    return row.count;
  }
  return {
    nativePid,
    sqliteAdapterCalls: {
      open: count(0, 'sqlite_open_calls'), prepare: count(1, 'sqlite_prepare_calls'),
      step: count(2, 'sqlite_step_calls'), exec: count(3, 'sqlite_exec_calls'),
    },
    currentness: {
      mixedChecks: count(18, 'current_calls'), additionalPreparedReadFullChecks: count(32, 'private_counter'),
      capturedReadAuthorization: count(23, 'captured_read_authorize_calls'),
      publisherAuthorization: count(24, 'publisher_authorize_calls'),
    },
    hostRoundTrips: null,
    sqliteReads: null,
    sqliteWrites: null,
    completeCurrentnessChecks: null,
    diskObservations: null,
    // These scopes are inclusive and can nest. Each command has its own Native process.
    // A command selecting a Client operation still includes setup and retirement counters.
    inclusivePhases: phases.filter(row => row.begins > 0).map(row => ({
      tag: row.tag, name: row.name, invocations: row.begins, sqlitePrepares: row.sql_prepares, currentCalls: row.current_calls,
    })),
  };
}

export function requireNativeSelectOneProcesses(operations: readonly Readonly<Pick<Operation,
  'label' | 'code' | 'signal' | 'nativePid' | 'launcherPid' | 'firstClose' | 'counters'>>[]) {
  assert.deepEqual(operations.map(operation => operation.label), ['open', 'start-wait', 'saved-0'],
    'SELECT 1 lacks the original Native command sequence');
  const processIds = new Set<number>();
  for (const operation of operations) {
    const {launcherPid, nativePid, counters} = operation;
    assert(operation.code === 0 && operation.signal === null && operation.firstClose === true &&
      isCount(launcherPid) && launcherPid > 0 && isCount(nativePid) && nativePid > 0 &&
      counters?.nativePid === nativePid, 'SELECT 1 lacks the original Native first-close observation');
    assert(nativePid !== launcherPid && !processIds.has(launcherPid) && !processIds.has(nativePid),
      'SELECT 1 requires distinct Native and launcher processes');
    processIds.add(launcherPid);
    processIds.add(nativePid);
  }
  const savedPhases = operations[2]!.counters!.inclusivePhases;
  assert(!savedPhases.some(phase => phase.tag === 2 || phase.tag === 3 || phase.tag === 4),
    'Native Saved repeated original preparation, execution or publication');
}

export async function retainNativeWorkloadDelivery(project: string, runId: string, delivery: PublishedResult,
  output: string, receipt: string, initial = false) {
  assert.equal(delivery.run_id, runId);
  let size = 0;
  const hash = createHash('sha256');
  for await (const block of createReadStream(join(project, output))) {
    size += block.length;
    hash.update(block);
  }
  const digest = hash.digest('hex');
  assert.equal(delivery.receipt.delivered_byte_count, size);
  assert.equal(delivery.receipt.delivered_sha256, digest);
  const retainedReceipt = await readFile(join(project, receipt));
  const retained = JSON.parse(retainedReceipt.toString('utf8'));
  if (initial) {
    assert.equal(retained.version, 'actql-run-receipt/0.1');
    assert.equal(retained.result_manifest_cid, delivery.receipt.result_manifest_cid);
    assert.equal(retained.result_manifest.run_definition_cid, delivery.receipt.run_definition_cid);
    assert.equal(retained.result_artifacts[delivery.receipt.result_name].result_artifact_cid, delivery.receipt.result_artifact_cid);
  } else assert.deepEqual(retained, delivery.receipt);
  return {name: delivery.receipt.result_name, output: `project/${output}`, receipt: `project/${receipt}`,
    bytes: size, sha256: digest, receiptSha256: sha(retainedReceipt), material: delivery.receipt};
}

export function selectNativeWorkloadSavedNames(availability: RunState['result_availability'], acknowledgedName?: string) {
  const names = Object.entries(availability).filter(([, result]) => result.state === 'available').map(([name]) => name);
  // The Run state in the response may predate a delivery acknowledged in the same response.
  if (acknowledgedName !== undefined && !names.includes(acknowledgedName)) names.push(acknowledgedName);
  return names;
}

export async function observeNativeOrdinaryWorkload(workload: Workload, launcher: string,
  env: NodeJS.ProcessEnv): Promise<WorkloadObservation> {
  const {request, root, reportedRows, largeResult} = workload;
  assert.equal(request.facade, 'native');
  const control = request.id === currentnessSelectOne;
  if (request.profile === 'explicit_large') return {kind: 'capability-unavailable', evidence: {
    requestedInputRows: request.inputRows, profileSupplied: false,
    reason: 'No admitted Native installation profile was supplied for this explicit large workload',
  }};
  const operations: Operation[] = [];
  async function command(label: string, argv: string[], cwd: string, permitRefusal = false) {
    let child: Command;
    let primary: unknown;
    try {child = await runNativeInstallCommand(launcher, argv, {cwd, env: {...env, ACTQL_NATIVE_TIMINGS: '1'}});}
    catch (error) {
      const record = (error as {commandRecord?: Command}).commandRecord;
      if (!record) throw error;
      child = record;
      if (!permitRefusal || record.code !== 1 || record.signal !== null || record.terminationReason || record.spawnFailure) {
        primary = error;
      }
    }
    const stdout = `${label}.stdout`, stderr = `${label}.stderr`;
    await writeFile(join(root, stdout), child.stdout, {mode: 0o600, flag: 'wx'});
    await writeFile(join(root, stderr), child.stderr, {mode: 0o600, flag: 'wx'});
    const traced = child.stderr.split('\n').some(line => line.startsWith('ACTQL_NATIVE_TIMINGS '));
    let counters: Operation['counters'] = null;
    let counterFailure: unknown;
    if (traced) try {
      counters = readNativeWorkloadCounters(child.stderr, child.pid);
    } catch (error) {counterFailure = error;}
    const nativePid = counters?.nativePid ?? null;
    const operation: Operation = {label, argv, clientCommand: describeNativeClientCommand(argv),
      code: child.code, signal: child.signal, launcherPid: child.pid, nativePid,
      firstClose: nativePid === null ? null : true, startedAt: child.startedAt, endedAt: child.endedAt,
      counters, ...(counterFailure === undefined ? {} : {counterFailure: 'Incomplete original Native observation'}),
      stdout: {path: stdout, sha256: sha(child.stdout)}, stderr: {path: stderr, sha256: sha(child.stderr)}};
    operations.push(operation);
    await writeFile(join(root, 'operations.jsonl'), JSON.stringify(operation) + '\n', {mode: 0o600, flag: 'a'});
    if (primary !== undefined) throw primary;
    if (counterFailure !== undefined) throw counterFailure;
    return child;
  }
  const project = join(root, 'project');
  await command('open', ['init', '--template', 'source-free', 'project'], root);
  const queryFile = control ? 'query.sql' : 'query.aql';
  const stored = join(project, queryFile);
  assert.equal(sha(request.text), request.sqlSha256);
  await writeFile(stored, request.text, {flag: 'wx', mode: 0o600});
  if (!control) {
    const check = await command('check', ['check', queryFile, '--format', 'aql', '--json'], project, true);
    if (request.expectedCheck === 'ordinary-array-refused') {
      const checkRefusal = requireOrdinaryCheckRefusal(JSON.parse(check.stdout), 0);
      return {kind: 'observed', evidence: {terminalOperation: 'check', operations, checkRefusal}};
    }
    if (check.code !== 0) return {kind: 'observed', evidence: {terminalOperation: 'check', operations}};
    const checked = JSON.parse(check.stdout) as {outcome?: string; report?: {runnable?: {verdict: string}}};
    assert(typeof checked.outcome === 'string', 'Missing original Native Check outcome');
    if (checked.report?.runnable?.verdict === 'no') return {kind: 'observed', evidence: {terminalOperation: 'check', operations}};
  }
  const freshSink = request.outputKind === 'result' ? ['--output', 'fresh.jsonl', '--receipt', 'fresh.json'] : [];
  const captured = await command('start-wait', ['run', queryFile, '--format', request.format, ...freshSink, '--json'], project, !control);
  if (captured.code !== 0) return {kind: 'observed', evidence: {terminalOperation: 'start-wait', operations}};
  const initial = JSON.parse(captured.stdout) as Run;
  const state = 'run' in initial ? initial.run : initial;
  assert(typeof state.run_id === 'string' && typeof state.status === 'string', 'Missing original Native state');
  if (control) assert.equal(state.status, 'succeeded', 'SELECT 1 did not finish successfully');
  if (state.status !== 'succeeded') return {kind: 'observed', evidence: {terminalOperation: 'start-wait', state, operations}};
  const fresh = 'deliveries' in initial && initial.deliveries.length === 1 && initial.deliveries[0]
    ? await retainNativeWorkloadDelivery(project, state.run_id, initial.deliveries[0], 'fresh.jsonl', 'fresh.json', true) : null;
  if (control) assert.equal(fresh?.sha256, sha(currentnessSelectOneRow), 'SELECT 1 delivered a different row');
  const results = [];
  await unlink(stored);
  const savedNames = selectNativeWorkloadSavedNames(state.result_availability, fresh?.name);
  for (const [position, name] of savedNames.entries()) {
    const output = `saved-${position}.jsonl`, receipt = `saved-${position}.json`;
    const child = await command(`saved-${position}`, ['result', state.run_id, '--result', name, '--format', 'jsonl',
      '--output', output, '--receipt', receipt, '--json'], project, true);
    if (child.code !== 0) continue;
    const {deliveries} = JSON.parse(child.stdout) as {deliveries: PublishedResult[]};
    const [delivery] = deliveries;
    assert(delivery && deliveries.length === 1);
    const saved = await retainNativeWorkloadDelivery(project, state.run_id, delivery, output, receipt);
    assert.equal(saved.name, name);
    if (fresh?.name === name) {
      assert.equal(saved.material.result_artifact_cid, fresh.material.result_artifact_cid);
      assert.equal(saved.material.result_manifest_cid, fresh.material.result_manifest_cid);
      assert.notEqual(saved.material.result_delivery_receipt_cid, fresh.material.result_delivery_receipt_cid);
      assert.equal(saved.sha256, fresh.sha256);
    }
    results.push(saved);
  }
  if (control) {
    assert.equal(results.length, 1, 'SELECT 1 Saved did not deliver exactly one named Result');
    requireNativeSelectOneProcesses(operations);
  }
  const comparisons = reportedRows === undefined ? undefined : {
    fresh: await compareOrdinaryReportedRows(reportedRows, fresh === null ? undefined :
      {path: join(root, fresh.output), sha256: fresh.sha256}),
    saved: await compareOrdinaryReportedRows(reportedRows, results.length !== 1 || !results[0] ? undefined :
      {path: join(root, results[0].output), sha256: results[0].sha256}),
  };
  const largeComparisons = largeResult === undefined ? undefined : {
    fresh: compareVerifiedLargeResult(largeResult, fresh ?? undefined),
    saved: compareVerifiedLargeResult(largeResult, results.length === 1 ? results[0] : undefined),
  };
  return {kind: 'observed', evidence: {terminalOperation: 'saved', state, operations, fresh, results,
    ...(comparisons === undefined ? {} : {reportedRows: comparisons}),
    ...(largeComparisons === undefined ? {} : {largeResult: largeComparisons})}};
}
