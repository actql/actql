// Actual child-process adapters for separately prepared ordinary packages.
// Never replay failed state or substitute the parent PID for a cold sample.
import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {createHash, type BinaryLike} from 'node:crypto';
import {appendFile, lstat, mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {arch, cpus, platform, release, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {assessLatency, recordOperationMeasurements, operationTargets} from './operation-performance.mjs';
import {nodeBenchmarkFailure, nodeBenchmarkInstrumentation, nodeOperationProtocol, verifyNodeBenchmarkPackages,
  type BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import type {LocalSession, RunReference} from '@actql/node';
import type {PublicLatencySample} from './operation-performance-sample-summary.mjs';

type Operation = 'cold-existing' | 'first-init';
type Mode = 'diagnostic' | 'final' | 'record-only';
type ChildConfig = {operation: Operation | 'seed'; consumer: string; stateId: string; iteration?: number; originalRun?: RunReference};
type ProcessOptions = {manifestPath: string; consumer: string; output: string; controlsPath: string; operation: Operation; mode?: Mode};
type BenchFailure = ReturnType<typeof nodeBenchmarkFailure>;
type Span = {name: string; clock: string; parent: string; startNs: number; endNs: number | null; completed: boolean};
type ChildSample = {pid: number; operation: ChildConfig['operation']; stateId: string;
  cleanup: {closed: boolean; failure?: BenchFailure; wallNs?: number}; completed: boolean; verified: boolean;
  stateKind: string; phaseSpans: Span[]; unobservedHostPhases: string[]; phaseScope: string;
  originalRun?: RunReference; firstQueryTiming?: {clock: string; parent: string; startNs: number; endNs: number | null};
  publicTiming?: PublicLatencySample['publicTiming']; actualSha256?: string; firstFailure?: BenchFailure;
  cpuUserUs?: number; cpuSystemUs?: number; operationCpuUserUs?: number; operationCpuSystemUs?: number;
  operationWallNs?: number; peakRssBytes?: number; rssScope?: string};
type FirstResult = {event: 'first-result'; pid: number; operation: ChildConfig['operation']; stateId: string};
type Binding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type ProcessSample = Awaited<ReturnType<typeof runChild>> & {cohortSha256: string; fixtureSha256: string; iteration: number};
type Series = Binding & {operation: Operation; mode: Mode; fixtureSha256: string; load: string;
  samples: ProcessSample[]; stoppedEarly: boolean; stopReason: string | null};
type ProcessReport = Binding & {sourceSha: string; mode: Mode; observedEnvironment: object;
  historyProtocol: ReturnType<typeof nodeOperationProtocol>; latency: Series[];
  functional: Binding & {rows: {operation: string; completed: boolean; expectedSha256: string; actualSha256?: string}[]};
  cleanup: {allChildrenExited: boolean; allOriginalClientsClosed: boolean}; fullAcceptance: false;
  phaseQualification: string; qualification: string; seed?: Awaited<ReturnType<typeof runChild>>;
  firstFailure?: Partial<BenchFailure> & {operation: string}; installedPayloadsUnchanged?: boolean;
  assessments?: ReturnType<typeof assessLatency>[]; measurements?: ReturnType<typeof recordOperationMeasurements>[];
  packageFailure?: string};

const hash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const integer = (n: unknown): n is number => Number.isSafeInteger(n) && (n as number) >= 0;
const expected = [{id: 1}];

// Only the parent may invoke the private sample worker. It imports the public
// installed entry and uses public Client/Execution/Result methods exclusively.
async function sample(config: ChildConfig) {
  assert(process.send && ['seed', 'cold-existing', 'first-init'].includes(config.operation));
  const cpuStart = process.cpuUsage(), started = process.hrtime.bigint();
  const row: ChildSample = {pid: process.pid, operation: config.operation, stateId: config.stateId,
    cleanup: {closed: false}, completed: false, verified: false,
    stateKind:config.operation==='cold-existing'?'cold-existing-state':config.operation==='seed'?'existing-state-preparation':'cold-new-state',
    phaseSpans:[],unobservedHostPhases:['initial activation','Request prepare/check/compile/Plan','execution','durable publication'],
    phaseScope:'Public spans only; activation/preparation remain inside submit, execution/publication inside wait/all-rows, not exclusive internal work'};
  const begin=(name: string)=>{const span: Span={name,clock:'child-monotonic',parent:['product-import','public-open','first-close'].includes(name)?'public-lifecycle':'first-new-query',startNs:Number(process.hrtime.bigint()),endNs:null,completed:false};row.phaseSpans.push(span);return span;};
  const end=(span: Span)=>{span.endNs=Number(process.hrtime.bigint());span.completed=true;};
  let client: LocalSession | undefined, failed = false;
  try {
    const importing=begin('product-import');
    const {open} = await import(pathToFileURL(join(config.consumer, 'node_modules/@actql/node/index.mjs')).href) as typeof import('@actql/node');
    end(importing);
    const opening=begin('public-open');client = await open({stateDir: config.stateId});end(opening);
    const submitting=begin('new-run-submission');
    const run = await client.startSource('SELECT 1 AS id', {format:'sql',
      requestId:config.operation==='seed'?'benchmark-seed':`benchmark-${config.operation}-${config.iteration}`});
    end(submitting);
    assert(run.ref !== null && typeof run.ref === 'object', 'Public Run reference is required');
    row.originalRun = run.ref; // Retain the actual new original BEFORE wait.
    if(config.operation==='cold-existing')assert.notDeepEqual(run.ref,config.originalRun,'Cold-existing must create a NEW Run');
    const waiting=begin('wait-execution-publication');
    assert.equal((await run.wait()).status, 'succeeded');end(waiting);
    const materializing=begin('all-result-rows');
    assert.deepEqual(await run.result('main').all(), expected);end(materializing);
    row.firstQueryTiming={clock:'child-monotonic',parent:'public-lifecycle',startNs:submitting.startNs,endNs:materializing.endNs};
    row.publicTiming = {kind: 'process-result-close', startNs: Number(started),
      observedNs: Number(process.hrtime.bigint())};
    // The parent records this notification on its own launch clock. Its IPC
    // delivery delay is explicit, never subtracted or scaled to child phases.
    process.send({event:'first-result',pid:process.pid,operation:config.operation,stateId:config.stateId});
    row.actualSha256 = hash(Buffer.from(JSON.stringify(expected)));
  } catch (error) {
    failed = true;
    row.firstFailure = nodeBenchmarkFailure(error);
  } finally {
    if (client) {
      const closing=begin('first-close');
      const closeStart = process.hrtime.bigint();
      if (row.publicTiming) row.publicTiming.closeStartNs = Number(closeStart);
      try { await client.close(); row.cleanup.closed = true;end(closing); }
      catch (error) {
        failed = true;
        row.cleanup.failure = nodeBenchmarkFailure(error);
      }
      row.cleanup.wallNs = Number(process.hrtime.bigint() - closeStart);
      if (row.publicTiming) row.publicTiming.closeEndNs = Number(process.hrtime.bigint());
    }
    // Both measurements end at the same process CPU snapshot.
    const cpu = process.cpuUsage();
    row.cpuUserUs = cpu.user; row.cpuSystemUs = cpu.system;
    row.operationCpuUserUs = cpu.user - cpuStart.user;
    row.operationCpuSystemUs = cpu.system - cpuStart.system;
    row.operationWallNs = Number(process.hrtime.bigint() - started);
    row.peakRssBytes = process.resourceUsage().maxRSS * 1024;
    row.rssScope = 'actual child process high-water RSS; not allocation or other-process memory';
    if (row.publicTiming) row.publicTiming.endNs = Number(started) + row.operationWallNs;
    row.completed = row.verified = !failed && row.cleanup.closed;
    await new Promise<void>((resolve, reject) => process.send!(row, error => error ? reject(error) : resolve()));
    process.disconnect!();
  }
  return row.verified ? 0 : 1;
}

async function runChild(config: ChildConfig, output: string, name: string) {
  const stdout: Buffer[] = [], stderr: Buffer[] = [], messages: ChildSample[] = [],
    resultNotifications: {value: FirstResult; wallNs: number}[] = [];
  let bytes = 0, overflow = false;
  // Do not inherit a profiler, preload or a source/runtime selection override.
  const env = Object.fromEntries(['HOME', 'USER', 'LOGNAME', 'LANG', 'LC_ALL', 'TZ', 'TMPDIR', 'PATH', 'SystemRoot']
    .filter(key => process.env[key] !== undefined).map(key => [key, process.env[key]]));
  const start = process.hrtime.bigint(), cpu = process.cpuUsage();
  const child = fork(fileURLToPath(import.meta.url), ['--sample', JSON.stringify(config)], {
    cwd: config.consumer, env, execArgv: [], stdio: ['ignore', 'pipe', 'pipe', 'ipc'],
  });
  const capture = (list: Buffer[]) => (data: Buffer) => {
    bytes += data.length;
    if (bytes <= 256 * 1024) list.push(data); else overflow = true;
  };
  child.stdout!.on('data', capture(stdout)); child.stderr!.on('data', capture(stderr));
  child.on('message', value => {
    if((value as FirstResult)?.event==='first-result')resultNotifications.push({value,wallNs:Number(process.hrtime.bigint()-start)} as {value: FirstResult; wallNs: number});
    else messages.push(value as ChildSample);
  });
  const terminal = await new Promise<{code: number | null; signal: NodeJS.Signals | null}>((resolve, reject) => {
    child.once('error', reject); child.once('close', (code, signal) => resolve({code, signal}));
  });
  const wallNs = Number(process.hrtime.bigint() - start), parentCpu = process.cpuUsage(cpu);
  await writeFile(join(output, `${name}.stdout`), Buffer.concat(stdout), {mode: 0o600, flag: 'wx'});
  await writeFile(join(output, `${name}.stderr`), Buffer.concat(stderr), {mode: 0o600, flag: 'wx'});
  const actual = messages.length === 1 ? messages[0] : null;
  let stateDirectory = null;
  try {
    const stat = await lstat(config.stateId);
    if (stat.isDirectory() && !stat.isSymbolicLink()) stateDirectory = {dev: stat.dev, ino: stat.ino,
      entryCount: (await readdir(config.stateId)).length};
  } catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error; }
  const valid = !overflow && actual?.pid === child.pid && actual?.operation === config.operation &&
    actual?.stateId === config.stateId && integer(actual?.cpuUserUs) && integer(actual?.cpuSystemUs);
  const firstResult=resultNotifications.length===1&&resultNotifications[0].value.pid===child.pid&&
    resultNotifications[0].value.operation===config.operation&&resultNotifications[0].value.stateId===config.stateId
    ? resultNotifications[0].wallNs:null;
  const verified = valid && integer(firstResult) && firstResult<=wallNs && stateDirectory?.entryCount! > 0 && terminal.code === 0 && terminal.signal === null &&
    actual.completed === true && actual.verified === true && actual.cleanup?.closed === true &&
    actual.actualSha256 === hash(Buffer.from(JSON.stringify(expected)));
  const observation = {pid: child.pid, stateId: config.stateId, wallNs, firstResultNs:firstResult,
    parentClock:{clock:'parent-elapsed-from-launch',firstResultNs:firstResult,exitNs:wallNs,notificationCount:resultNotifications.length,
      scope:'Parent launch -> received all-rows notification (includes IPC delivery); parent launch -> natural exit. Neither is a child-clock subtraction.'}, ...terminal, verified,
    completed: verified, overflow, stateDirectory, childObservation: actual,
    cpuUserUs: valid ? actual.cpuUserUs : parentCpu.user,
    cpuSystemUs: valid ? actual.cpuSystemUs : parentCpu.system,
    cpuScope: valid ? 'actual-child-startup-through-close; other processes and post-close reporting/exit excluded'
      : 'collector-process-only; child CPU unavailable',
    childCpuAvailable: valid,
    ...(actual?.peakRssBytes ? {peakRssBytes: actual.peakRssBytes, rssScope: actual.rssScope} : {}),
    ...(actual?.publicTiming ? {publicTiming: actual.publicTiming} : {}),
    ...(!verified ? {error: actual?.firstFailure?.message ?? actual?.cleanup?.failure?.message ??
      'Child did not supply a valid verified public completion and awaited close'} : {})};
  await writeFile(join(output, `${name}.json`), JSON.stringify(observation, null, 2) + '\n', {mode: 0o600, flag: 'wx'});
  return observation;
}

export async function runNodeProcessBenchmark({manifestPath, consumer, output, controlsPath,
  operation, mode = 'diagnostic'}: ProcessOptions) {
  assert(['cold-existing', 'first-init'].includes(operation));
  assert(['diagnostic', 'final', 'record-only'].includes(mode));
  consumer = resolve(consumer); output = resolve(output);
  const manifestBytes = await readFile(manifestPath), manifest: BenchmarkPackageManifest & {sourceSha:string} = JSON.parse(manifestBytes as unknown as string);
  const controls: {sourceSha: string; cohortSha256: string; environment: unknown; historyProtocolSha256: string; load: string} =
    JSON.parse((await readFile(controlsPath)) as unknown as string);
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.equal(controls.sourceSha, manifest.sourceSha);
  assert.equal(controls.cohortSha256, hash(manifestBytes));
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0].model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  assert.deepEqual(controls.environment, environment);
  assert(['isolated', 'concurrent'].includes(controls.load));
  const protocol = nodeOperationProtocol(mode);
  assert.equal(controls.historyProtocolSha256, hash(Buffer.from(JSON.stringify(protocol))));
  const before = await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  await mkdir(output, {mode: 0o700}); // No existing benchmark/state is accepted.
  const identity = {cohortSha256: hash(manifestBytes),
    fixtureSha256: hash(Buffer.from('SELECT 1 AS id\n[{"id":1}]\n'))};
  const binding = {cohortSha256: identity.cohortSha256,
    environmentSha256: hash(Buffer.from(JSON.stringify(environment))),
    historyProtocolSha256: controls.historyProtocolSha256};
  const series: Series = {operation, mode, ...identity, ...binding, ...nodeBenchmarkInstrumentation(), load: controls.load,
    samples: [], stoppedEarly: false, stopReason: null};
  const report: ProcessReport = {sourceSha: manifest.sourceSha, ...binding, mode, observedEnvironment: environment,
    historyProtocol: protocol, latency: [series], functional: {...binding, rows: []},
    cleanup: {allChildrenExited: false, allOriginalClientsClosed: false}, fullAcceptance: false,
    phaseQualification:'Public boundary clocks; internal activation/prepare/compile/execution/commit remain unresolved and must not be inferred from enclosing spans',
    qualification: 'Selected process operation only; no OS page-cache eviction or other release gate is inferred.'};
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  let originalRun: RunReference | undefined, seed: Awaited<ReturnType<typeof runChild>> | undefined, primary: unknown, hasPrimary = false;
  const state = join(output, 'existing-state'), pids = new Set();
  try {
    if (operation === 'cold-existing') {
      seed = await runChild({operation: 'seed', consumer, stateId: state}, output, 'seed');
      report.seed = seed;
      if (!seed.verified) {
        report.firstFailure = {operation: 'seed', message: seed.error};
        series.stoppedEarly = true; series.stopReason = 'Seed failed; no cold samples or resend';
      } else { originalRun = seed.childObservation!.originalRun; pids.add(seed.pid); }
    }
    const count = mode === 'final' ? operationTargets[operation].samples : 3;
    if (!seed || seed.verified) for (let iteration = 0; iteration < count; iteration++) {
      const stateId = operation === 'cold-existing' ? state : join(output, `new-state-${iteration}`);
      const result = await runChild({operation, consumer, stateId, iteration, ...(originalRun ? {originalRun} : {})},
        output, `sample-${iteration}`);
      assert(!pids.has(result.pid), 'A process sample reused another sample/seed PID'); pids.add(result.pid);
      const row = {...identity, iteration, ...result};
      series.samples.push(row);
      await appendFile(join(output, 'samples.jsonl'), JSON.stringify({operation, ...row}) + '\n', {mode: 0o600});
      await save();
      if (!result.verified || (mode !== 'record-only' && result.wallNs > operationTargets[operation].p95Ms! * 1e6 * 10)) {
        series.stoppedEarly = true;
        series.stopReason = result.verified ? 'Slow diagnostic; final distribution not measured' : 'Public functional failure';
        if (!result.verified) report.firstFailure = {operation, message: result.error};
        break;
      }
    }
    report.functional.rows.push({operation,
      completed: series.samples.length > 0 && series.samples.every(row => row.verified),
      expectedSha256: hash(Buffer.from(JSON.stringify(expected))),
      ...(series.samples.length && series.samples.every(row => row.verified)
        ? {actualSha256: hash(Buffer.from(JSON.stringify(expected)))} : {})});
  } catch (error) {
    hasPrimary = true; primary = error;
    report.firstFailure = {operation, ...nodeBenchmarkFailure(error)};
  }
  finally {
    report.cleanup.allChildrenExited = true; // runChild resolves only after actual close/exit.
    report.cleanup.allOriginalClientsClosed = (!seed || seed.childObservation?.cleanup?.closed === true) &&
      series.samples.every(row => row.childObservation?.cleanup?.closed === true);
    try { assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before); report.installedPayloadsUnchanged = true; }
    catch (error) {
      if (!hasPrimary) {hasPrimary = true; primary = error;}
      report.packageFailure = nodeBenchmarkFailure(error).message;
    }
    report.assessments = mode === 'record-only' ? [] : [assessLatency(series)];
    if (mode === 'record-only' && !report.firstFailure && !hasPrimary &&
        report.cleanup.allChildrenExited && report.cleanup.allOriginalClientsClosed) {
      report.measurements = [recordOperationMeasurements(series)];
    }
    await save();
  }
  if (hasPrimary) throw primary;
  return report;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    if (process.argv[2] === '--sample') {
      assert.equal(process.argv.length, 4);
      process.exitCode = await sample(JSON.parse(process.argv[3]));
    } else {
      const args = process.argv.slice(2), options: Partial<Record<keyof ProcessOptions, string>> = {};
      assert.equal(args.length % 2, 0);
      for (let n = 0; n < args.length; n += 2) {
        const key = ({'--manifest': 'manifestPath', '--consumer': 'consumer', '--output': 'output',
          '--controls': 'controlsPath', '--mode': 'mode', '--operation': 'operation'} as Partial<Record<string, keyof ProcessOptions>>)[args[n]];
        assert(key && !Object.hasOwn(options, key)); options[key] = args[n + 1];
      }
      for (const key of ['manifestPath', 'consumer', 'output', 'controlsPath', 'operation'] as const) assert(options[key]);
      const report = await runNodeProcessBenchmark(options as ProcessOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, operation: options.operation,
        assessments: report.assessments, fullAcceptance: false}));
      process.exitCode = report.firstFailure || !report.cleanup.allChildrenExited ||
        !report.cleanup.allOriginalClientsClosed || report.assessments!.some(row => row.status !== 'passed') ? 1 : 0;
    }
  } catch (error) { console.error(nodeBenchmarkFailure(error).message); process.exitCode = 2; }
}
