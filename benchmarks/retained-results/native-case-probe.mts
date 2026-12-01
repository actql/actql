import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {existsSync} from 'node:fs';
import {mkdir, mkdtemp, rm, readFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';
import {promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import {retainedCase, retainedMatrix, workloads} from './fixtures.mjs';
import {registeredLocalEligibility} from './candidate-eligibility.mjs';
import {nativeRegisteredResidentOffer} from './managed-configuration.mjs';
import {prepareNativeDirectProduct, executeNativeDirectProduct,
  admitNativeDirectProduct} from './native-direct-product.mjs';

// Registered-case native product-path diagnostic. It now retains task output
// independently; formal four-comparator acceptance remains a separate run.
const [caseId, ...extra] = process.argv.slice(2);
if (!caseId) throw new TypeError('Expected one exact registered case ID');
const options = new Map<string, string | true>();
for (const arg of extra) {
  if (arg === '--training' && !options.has('training')) {
    options.set('training', true);
    continue;
  }
  const match = /^--(native-ms|local-task-ms|native-task-ms|source-database|resident-policy|phase-observer|resident-estimates|attempt-cap|stop-after-task)=(.+)$/.exec(arg);
  if (!match || options.has(match[1])) throw new TypeError('InvalidNativeProbeOption');
  options.set(match[1], match[2]);
}
const registered = retainedMatrix().find(item => item.id === caseId);
let fixture = registered;
if (!fixture && options.get('training') === true) {
  const [workload, layout, rowText, ...remaining] = caseId.split('/');
  if (remaining.length || !/^[1-9][0-9]*$/.test(rowText ?? '')) {
    throw new TypeError('InvalidNativeTrainingCase');
  }
  fixture = retainedCase(workload, layout, Number(rowText));
}
if (!fixture) throw new TypeError(`Unknown registered case: ${caseId}`);
const nativeMs = (options.get('native-ms') as string | undefined) ?? '1000';
const rates = (name: string) => {
  const raw = options.get(name) as string | undefined;
  if (raw === undefined) return undefined;
  const values = raw.split(',');
  if (!values.every(value => /^(0|[1-9][0-9]*)$/.test(value) &&
      BigInt(value) <= 2147483647n)) throw new TypeError('InvalidNativeProbeRate');
  return values;
};
if (!/^(0|[1-9][0-9]*)$/.test(nativeMs) ||
    BigInt(nativeMs) > 2147483647n) throw new TypeError('InvalidNativeProbeEstimate');
// Absent: the product selection (nativeRegisteredResidentOffer). Present: an explicit
// diagnostic override.
const residentText = options.get('resident-policy') as string | undefined;
if (residentText !== undefined && !['true', 'false'].includes(residentText)) {
  throw new TypeError('InvalidNativeResidentPolicy');
}
const residentPolicy = residentText === undefined
  ? nativeRegisteredResidentOffer : residentText === 'true';
const phaseObserverText = (options.get('phase-observer') as string | undefined) ?? 'false';
if (!['true', 'false'].includes(phaseObserverText)) throw new TypeError('InvalidNativePhaseObserver');
const phaseObserver = phaseObserverText === 'true';
const residentEstimates: unknown = options.has('resident-estimates')
  ? JSON.parse(await readFile(resolve(options.get('resident-estimates') as string), 'utf8')) : undefined;
const localRates = rates('local-task-ms');
const nativeRates = rates('native-task-ms');
const localEligible = registeredLocalEligibility(fixture).eligible;
const expectedTasks = fixture.workload === workloads[1] ? 4 : 3;
if (localRates && (!localEligible || localRates.length !== expectedTasks) ||
    nativeRates && (nativeRates.length !== expectedTasks ||
      localEligible && !localRates)) throw new TypeError('IncompleteNativeProbeProfile');
const root = fileURLToPath(new URL('../../', import.meta.url));
const scratchRoot = resolve(process.env.ACTQL_TEST_SCRATCH_ROOT ?? tmpdir(),
  'actql-native-retained-case-probe');
await mkdir(scratchRoot, {recursive: true});
const directory = await mkdtemp(join(scratchRoot, 'run-'));
const run = promisify(execFile);
let observedExecution: Awaited<ReturnType<typeof executeNativeDirectProduct>> | undefined;

try {
  const database = options.has('source-database')
    ? resolve(options.get('source-database') as string) : join(directory, 'source.duckdb');
  if (options.has('source-database')) {
    assert(existsSync(database), 'NativeMatchedSourceUnavailable');
  } else {
    await run(process.execPath, [
      join(root, 'adapters/connectors/duckdb/node/bench/create-retained-source.mjs'),
      database, fixture.workload, fixture.layout, String(fixture.rows),
    ], {cwd: root, timeout: fixture.limits.timeoutMs});
  }
  const invocation = await prepareNativeDirectProduct({root, fixture,
    database, directory, nativeMs, localRates, nativeRates, residentPolicy, phaseObserver,
    residentEstimates,
    ...(options.has('attempt-cap') ? {attemptCap: Number(options.get('attempt-cap'))} : {}),
    ...(options.has('stop-after-task') ? {stopAfterTask: Number(options.get('stop-after-task'))} : {})});
  assert.equal(invocation.finalTask, expectedTasks);
  assert.equal(invocation.localEligible, localEligible);
  if (options.has('stop-after-task')) {
    const {stdout} = await run(invocation.binary, invocation.arguments,
      {cwd: root, timeout: fixture.limits.timeoutMs, maxBuffer: 1024 * 1024});
    const record: unknown = JSON.parse(stdout.trim().split('\n').at(-1)!);
    assert.equal((record as {status?: unknown}).status, 'stopped-between-tasks');
    console.log(JSON.stringify({kind: 'native-case-probe-diagnostic',
      status: 'stopped-between-tasks-diagnostic', case: fixture.id, host: 'native', record,
      observations: stdout.split('\n').filter(line =>
        /^(owner-observation|compute-candidates|compute-explanation|compute-choice|phase-time-us|physical-phase-event):/.test(line))}));
  } else {
    const execution = await executeNativeDirectProduct(invocation,
      {root, timeoutMs: fixture.limits.timeoutMs});
    observedExecution = execution;
    const admitted = admitNativeDirectProduct(fixture, invocation, execution);
    console.log(JSON.stringify({
      kind: 'native-case-probe-diagnostic', status: 'verified-diagnostic', case: fixture.id,
      scope: registered ? 'registered-feasibility' : 'calibration-training',
      elapsedMilliseconds: admitted.processCycleMs,
      executionMilliseconds: admitted.executionMs,
      cleanupMilliseconds: admitted.cleanupMs,
      taskIntervals: admitted.taskIntervals,
      taskUsages: admitted.taskUsages,
      taskHoldings: admitted.taskHoldings,
      selections: admitted.selections,
      taskResidents: execution.taskResidents,
      host: 'native',
      ownerCorrespondence: admitted.ownerCorrespondence,
      physicalPhases: admitted.physicalPhases,
      preparation: admitted.preparation,
      physicalPhaseEvents: execution.physicalPhaseEvents,
      acquisitionChoice: admitted.acquisitionChoice,
      result: admitted.record,
      acquisitionEvidenceMetadata: admitted.acquisitionEvidenceMetadata,
      sourceMode: options.has('source-database') ? 'existing' : 'generated',
      selectionInput: {nativeMs, localEligible, localRates, nativeRates,
        residentPolicy, phaseObserver, residentEstimates},
    }));
  }
} catch (caught) {
  const error = caught as Error & {stdout?: string; stderr?: string; code?: unknown; signal?: string};
  const output = String(error.stdout ?? observedExecution?.stdout ?? '').trim().split('\n');
  console.log(JSON.stringify({
    kind: 'native-case-probe-diagnostic', status: 'failed', case: fixture.id,
    name: error.name,
    message: error.stdout ? undefined : error.message?.split('\n')[0],
    code: error.code ?? null, signal: error.signal ?? null,
    phases: output.filter(line => line.startsWith('phase:')),
    strategyRejections: output.filter(line => line.startsWith('strategy-rejection:')),
    terminal: output.at(-1),
    stderr: String(error.stderr ?? ''),
    observations: output.filter(line => /^(owner-observation|compute-candidates|compute-explanation|compute-choice|phase-time-us|physical-phase-event):/.test(line)),
  }));
  process.exitCode = 1;
} finally {
  await rm(directory, {recursive: true, force: true});
}
