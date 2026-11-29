import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {lstat, readdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {hash, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import {integer} from './operation-performance-sample-summary.mjs';
import type {LocalSession, open as openLocal} from '../packages/node/index.js';
import type {RunReference} from '../packages/sdk/index.mjs';

type ProcessCase = 'seed' | 'cold-existing' | 'first-init';
type ChildConfig = {operation: ProcessCase; consumer: string; stateId: string; iteration?: number; originalRun?: RunReference};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type PhaseSpan = {name: string; clock: string; parent: string; startNs: number; endNs: number | null; completed: boolean};
type PublicTiming = {kind: string; startNs: number; observedNs: number;
  closeStartNs?: number; closeEndNs?: number; endNs?: number};
type ChildObservation = {
  pid: number; operation: ProcessCase; stateId: string;
  cleanup: {closed: boolean; failure?: Failure; wallNs?: number};
  completed: boolean; verified: boolean; stateKind: string; phaseSpans: PhaseSpan[];
  unobservedHostPhases: string[]; phaseScope: string;
  originalRun?: RunReference; firstQueryTiming?: Omit<PhaseSpan, 'name' | 'completed'>;
  publicTiming?: PublicTiming; actualSha256?: string; firstFailure?: Failure;
  cpuUserUs?: number; cpuSystemUs?: number; operationCpuUserUs?: number; operationCpuSystemUs?: number;
  operationWallNs?: number; peakRssBytes?: number; rssScope?: string;
};
type FirstResultNotification = {event: 'first-result'; pid: number; operation: ProcessCase; stateId: string};

export const expected = [{id: 1}];

// Only the parent may invoke the private sample worker. It imports the public
// installed entry and uses public Client/Execution/Result methods exclusively.
export async function sample(config: ChildConfig) {
  assert(process.send && ['seed', 'cold-existing', 'first-init'].includes(config.operation));
  const cpuStart = process.cpuUsage(), started = process.hrtime.bigint();
  const row: ChildObservation = {pid: process.pid, operation: config.operation, stateId: config.stateId,
    cleanup: {closed: false}, completed: false, verified: false,
    stateKind:config.operation==='cold-existing'?'cold-existing-state':config.operation==='seed'?'existing-state-preparation':'cold-new-state',
    phaseSpans:[],unobservedHostPhases:['initial activation','Request prepare/check/compile/Plan','execution','durable publication'],
    phaseScope:'Public spans only; activation/preparation remain inside submit, execution/publication inside wait/all-rows, not exclusive internal work'};
  const begin = (name: string) => {
    const span: PhaseSpan = {name, clock: 'child-monotonic',
      parent: ['product-import', 'public-open', 'first-close'].includes(name) ? 'public-lifecycle' : 'first-new-query',
      startNs: Number(process.hrtime.bigint()), endNs: null, completed: false};
    row.phaseSpans.push(span);
    return span;
  };
  const end = (span: PhaseSpan) => {
    span.endNs = Number(process.hrtime.bigint());
    span.completed = true;
  };
  let client: LocalSession | undefined, failed = false;
  try {
    const importing=begin('product-import');
    const {open}: {open: typeof openLocal} = await import(pathToFileURL(join(config.consumer, 'node_modules/@actql/node/index.mjs')).href);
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
    const cpu = process.cpuUsage(), operationCpu = process.cpuUsage(cpuStart);
    row.cpuUserUs = cpu.user; row.cpuSystemUs = cpu.system;
    row.operationCpuUserUs = operationCpu.user; row.operationCpuSystemUs = operationCpu.system;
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

export async function runChild(config: ChildConfig, output: string, name: string, childEntry: string) {
  const stdout: Buffer[] = [], stderr: Buffer[] = [], messages: ChildObservation[] = [];
  const resultNotifications: {value: FirstResultNotification; wallNs: number}[] = [];
  let bytes = 0, overflow = false;
  // Do not inherit a profiler, preload or a source/runtime selection override.
  const env = Object.fromEntries(['HOME', 'USER', 'LOGNAME', 'LANG', 'LC_ALL', 'TZ', 'TMPDIR', 'PATH', 'SystemRoot']
    .filter(key => process.env[key] !== undefined).map(key => [key, process.env[key]]));
  const start = process.hrtime.bigint(), cpu = process.cpuUsage();
  const child = fork(childEntry, ['--sample', JSON.stringify(config)], {
    cwd: config.consumer, env, execArgv: [], stdio: ['ignore', 'pipe', 'pipe', 'ipc'],
  });
  const capture = (list: Buffer[]) => (data: Buffer) => {
    bytes += data.length;
    if (bytes <= 256 * 1024) list.push(data); else overflow = true;
  };
  child.stdout!.on('data', capture(stdout)); child.stderr!.on('data', capture(stderr));
  child.on('message', value => {
    if ((value as FirstResultNotification | null)?.event === 'first-result')
      resultNotifications.push({value: value as FirstResultNotification, wallNs: Number(process.hrtime.bigint() - start)});
    else messages.push(value as ChildObservation);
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
  const firstResult = resultNotifications.length === 1 && resultNotifications[0].value.pid === child.pid &&
    resultNotifications[0].value.operation === config.operation && resultNotifications[0].value.stateId === config.stateId
    ? resultNotifications[0].wallNs : null;
  const verified = valid && integer(firstResult) && firstResult <= wallNs && stateDirectory?.entryCount! > 0 &&
    terminal.code === 0 && terminal.signal === null &&
    actual!.completed === true && actual!.verified === true && actual!.cleanup?.closed === true &&
    actual!.actualSha256 === hash(Buffer.from(JSON.stringify(expected)));
  const observation = {pid: child.pid, stateId: config.stateId, wallNs, firstResultNs:firstResult,
    parentClock:{clock:'parent-elapsed-from-launch',firstResultNs:firstResult,exitNs:wallNs,notificationCount:resultNotifications.length,
      scope:'Parent launch -> received all-rows notification (includes IPC delivery); parent launch -> natural exit. Neither is a child-clock subtraction.'}, ...terminal, verified,
    completed: verified, overflow, stateDirectory, childObservation: actual,
    cpuUserUs: valid ? actual!.cpuUserUs : parentCpu.user,
    cpuSystemUs: valid ? actual!.cpuSystemUs : parentCpu.system,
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
