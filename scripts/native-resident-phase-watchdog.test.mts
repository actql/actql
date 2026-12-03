// The actual private harness supervisor with real owned child processes.
// These mechanism cases import no Native/Host runtime and issue no cleanup ACK.
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {fork} from 'node:child_process';
import {EventEmitter, once} from 'node:events';
import {readFileSync} from 'node:fs';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {parse, type Program} from 'acorn';
import {nativeResidentPortableCoreBuildArgs} from './native-resident-portable-preparation.mjs';

type Statement = Program['body'][number];
type VariableDeclaration = Extract<Statement, {type: 'VariableDeclaration'}>;
type Identifier = {name: string};
type OriginalPhase = {phase: string; line: number};
type WatchdogObservation = Partial<OriginalPhase> & {event: string; cleanup?: string};
type WatchdogResult = {code: number; timedOut: boolean; signal: NodeJS.Signals | null;
  lastPhase?: OriginalPhase};
type WatchdogOptions = {phaseTimeoutMilliseconds?: number; killGraceMilliseconds?: number;
  report(record: WatchdogObservation): void};
type Watchdog = (script: string, options: WatchdogOptions) => Promise<WatchdogResult>;
type PreparationTiming = {scope: string; phase: string; milliseconds: number; succeeded: boolean};

const source = readFileSync(new URL('./test-native-resident-site.mjs', import.meta.url), 'utf8');
const syntax = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
const declaration = syntax.body.find(node => node.type === 'VariableDeclaration' &&
  node.declarations.some(value => (value.id as Identifier).name === 'residentPhaseKinds')) as VariableDeclaration;
const initializer = declaration.declarations.find(value => (value.id as Identifier).name === 'residentPhaseKinds')!.init!;
const kinds: Set<string> = Function(`return (${source.slice(initializer.start, initializer.end)});`)();
const original = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
  node.id!.name === 'runResidentPhaseWatchdog');
assert(original);
const supervise: Watchdog = Function('fork', 'residentPhaseKinds', `return (${source.slice(original.start, original.end)});`)(fork, kinds);

test('Resident consumer diagnostics preserve the original refusal under relay noise without private fields',()=>{
  const declaration=syntax.body.find(node=>node.type==='FunctionDeclaration' &&
    node.id!.name==='residentConsumerFailureSummary');
  assert(declaration);
  const summarize=Function(`return (${source.slice(declaration.start,declaration.end)});`)();
  const refused={kind:'consumer-refused',reason:'retained-input',boundary:'producer-route',request_cid:'private-request',
    body:'private-frame',message:'private-message'};
  const lines=[{kind:'holder-input-frame',operation:'retained-plan'},
    {kind:'holder-input-frame',operation:'consumer',holder_request_cid:'private-holder'},refused,
    ...Array.from({length:1000},()=>({kind:'consumer-relayed',sent:'false',request_cid:'private-request'})),
    {kind:'consumer-accept-pending',reason:'private-provider-message',boundary:'private-frame'},
    {kind:'private-event',reason:'private-provider-message'}];
  const original=JSON.stringify(lines);
  assert.deepEqual(summarize(lines),[
    {kind:'holder-input-frame',operation:'consumer',count:1},
    {kind:'consumer-refused',reason:'retained-input',boundary:'producer-route',count:1},
    {kind:'consumer-relayed',sent:false,count:1000},
    {kind:'consumer-accept-pending',reason:'unselected',boundary:'unselected',count:1},
  ]);
  assert.equal(JSON.stringify(lines),original);
  assert.equal(JSON.stringify(summarize(lines)).includes('private-'),false);
  assert.deepEqual(summarize([]),[]);
});

test('First original Native allocation failure retains exact closed scalars without private stderr', () => {
  const declaration = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'residentAllocationFailureSummary');
  assert(declaration);
  const summarize = Function(`return (${source.slice(declaration.start, declaration.end)});`)();
  const line = 'actql-scoped-allocation-failed requested=24 known=1 depth=1 active=1 current=1' +
    ' occupied=4096 peak=4096 control=2 pages=8192 page_bytes=4096 status=-1' +
    ' extent_domain=0 managed_prepared=1 managed_preparing=0 managed_remaining=0 managed_maximum=8192';
  const result = summarize('private-path/private-token\n' + line + '\nprivate-body\n' +
    line.replace('requested=24', 'requested=99') + '\n');
  assert.equal(result.requested, '24'); assert.equal(result.status, '-1');
  assert.equal(result.extent_domain, '0'); assert.equal(result.managed_prepared, '1');
  assert.equal(result.managed_preparing, '0'); assert.equal(result.managed_remaining, '0');
  assert.equal(result.managed_maximum, '8192'); assert.equal(Object.keys(result).length, 16);
  assert(!JSON.stringify(result).includes('private-'));
  assert.equal(summarize(line.replace('requested=24', 'requested=18446744073709551615')).requested,
    '18446744073709551615');
  for (const changed of [line + ' body=private-body', 'private-prefix ' + line,
    line.replace(' depth=1', ''), line.replace('requested=24', 'requested=18446744073709551616'),
    line.replace('status=-1', 'status=-2147483649'), line.replace('known=1', 'known=NaN')]) {
    assert.equal(summarize(changed), null);
  }
  assert.equal(summarize('private-error'), null);
});

test('Original Resident failure artifact retains only closed observations and never overwrites evidence', async t => {
  const summary = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'residentConsumerFailureSummary');
  const writer = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'retainResidentConsumerFailureSummary');
  assert(summary); assert(writer);
  const reports: string[] = [];
  const allocation = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'residentAllocationFailureSummary');
  assert(allocation);
  const retain = Function('writeFile', 'join', 'residentConsumerFailureSummary', 'residentAllocationFailureSummary', 'console',
    `return (${source.slice(writer.start, writer.end)});`)(writeFile, join,
    Function(`return (${source.slice(summary.start, summary.end)});`)(),
    Function(`return (${source.slice(allocation.start, allocation.end)});`)(),
    {error: (value: string) => reports.push(value)});
  const directory = await mkdtemp(join(tmpdir(), 'actql-resident-original-summary-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const lines = [{kind: 'consumer-refused', reason: 'retained-input', boundary: 'producer-route',
    body: 'private-body', request_cid: 'private-request', message: 'private-error'}];
  await retain(directory, lines, 'private-path\nactql-scoped-allocation-failed requested=24' +
    ' known=1 depth=1 active=1 current=1 occupied=4096 peak=4096 control=2 pages=8192' +
    ' page_bytes=4096 status=-1 extent_domain=0 managed_prepared=1 managed_preparing=0' +
    ' managed_remaining=0 managed_maximum=8192\nprivate-error\n');
  const path = join(directory, 'resident-consumer-summary.json');
  const original = await readFile(path, 'utf8');
  assert.deepEqual(JSON.parse(original), {version: 1, diagnosticOnly: true, observations: [
    {kind: 'consumer-refused', reason: 'retained-input', boundary: 'producer-route', count: 1},
  ], allocationFailure: {requested: '24', known: '1', depth: '1', active: '1', current: '1',
    occupied: '4096', peak: '4096', control: '2', pages: '8192', page_bytes: '4096', status: '-1',
    extent_domain: '0', managed_prepared: '1', managed_preparing: '0', managed_remaining: '0',
    managed_maximum: '8192'}});
  assert(!original.includes('private-'));
  assert(!reports.join('\n').includes('private-'));
  await retain(directory, [{kind: 'consumer-failed', reason: 'protocol'}]);
  assert.equal(await readFile(path, 'utf8'), original);
  assert.equal(reports.at(-1), 'NativeResidentFailureSummaryUnavailable');
  // A missing destination also cannot replace the original failed test/cleanup.
  await assert.doesNotReject(retain(join(directory, 'absent'), lines));
  assert.equal(reports.at(-1), 'NativeResidentFailureSummaryUnavailable');
});

async function childFixture(t: TestContext, body: string) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-resident-watchdog-'));
  const script = join(directory, 'child.mjs');
  await writeFile(script, body);
  t.after(() => rm(directory, {recursive: true, force: true}));
  return {directory, script};
}
const phase = (name: string, line: number) => `process.send({kind:'native-resident-phase',phase:${JSON.stringify(name)},line:${line}});`;

test('Native Resident watchdog fails a real stalled original group and preserves the last safe phase', {timeout: 5000}, async t => {
  const f = await childFixture(t, `import{writeFileSync}from'node:fs';
    writeFileSync(new URL('./original.txt',import.meta.url),'original failure evidence');
    process.on('SIGTERM',()=>{});setInterval(()=>{},1000);
    ${phase('bundle-activated', 1)}${phase('engine-contracts-enter', 2)}`);
  const reports: WatchdogObservation[] = [];
  const result = await supervise(f.script, {phaseTimeoutMilliseconds: 100,
    killGraceMilliseconds: 100, report: value => reports.push(value)});
  assert.equal(result.code, 124);
  assert.equal(result.timedOut, true);
  assert.equal(result.signal, 'SIGKILL');
  assert.deepEqual(result.lastPhase, {phase: 'engine-contracts-enter', line: 2});
  assert.deepEqual(reports.at(-1), {event: 'timeout', phase: 'engine-contracts-enter',
    line: 2, cleanup: 'unconfirmed'});
  assert.equal(await readFile(join(f.directory, 'original.txt'), 'utf8'), 'original failure evidence');
});

test('Native Resident watchdog retains an original nonzero child outcome without substituting timeout or cleanup', {timeout: 5000}, async t => {
  const f = await childFixture(t, `${phase('bundle-activated', 1)}${phase('run-materials-enter', 2)}process.exit(7);`);
  const reports: WatchdogObservation[] = [];
  const result = await supervise(f.script, {phaseTimeoutMilliseconds: 1000,
    report: value => reports.push(value)});
  assert.equal(result.code, 7);
  assert.equal(result.timedOut, false);
  assert.equal(result.signal, null);
  assert.equal(reports.some(value => value.event === 'timeout'), false);
});

test('Native Resident concurrent stop identifies the remaining control without confirming cleanup', {timeout: 5000}, async t => {
  const declaration = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'stopConcurrentResidentControls');
  assert(declaration);
  const f = await childFixture(t, `import{fork}from'node:child_process';import{once}from'node:events';
    process.on('SIGTERM',()=>{});
    const residentPhase=phase=>process.send({kind:'native-resident-phase',phase,line:7});
    const stop=${source.slice(declaration.start, declaration.end)};
    const start=mode=>{const child=fork(new URL('./control.mjs',import.meta.url),[mode],
      {stdio:['ignore','ignore','ignore','ipc']});return{child,exited:once(child,'exit')};};
    const left=start('normal'),right=start('ignore-term');
    await Promise.all([once(left.child,'message'),once(right.child,'message')]);
    residentPhase('bundle-activated');await stop(left,right);`);
  await writeFile(join(f.directory, 'control.mjs'), `
    if(process.argv[2]==='ignore-term')process.on('SIGTERM',()=>{});
    setInterval(()=>{},1000);process.send({ready:true});`);
  const reports: WatchdogObservation[] = [];
  const result = await supervise(f.script, {phaseTimeoutMilliseconds: 200,
    killGraceMilliseconds: 100, report: value => reports.push(value)});
  assert.equal(result.code, 124);
  assert.equal(result.timedOut, true);
  assert.deepEqual(result.lastPhase, {phase: 'concurrent-left-exit-return', line: 7});
  assert.equal(reports.some(value => value.phase === 'concurrent-right-exit-return'), false);
  assert.deepEqual(reports.at(-1), {event: 'timeout', phase: 'concurrent-left-exit-return',
    line: 7, cleanup: 'unconfirmed'});
});

test('Native Resident watchdog settles after force stop precedes child close while the group remains observable', async () => {
  const child = new EventEmitter() as EventEmitter & {pid: number};
  child.pid = 43123;
  const supervisor = new EventEmitter() as EventEmitter & {argv: string[]; kill(pid: number, signal: NodeJS.Signals): boolean};
  supervisor.argv = ['node', 'watchdog'];
  const signals: NodeJS.Signals[] = [], timers: (() => void)[] = [], reports: WatchdogObservation[] = [];
  supervisor.kill = (pid, signal) => {
    assert.equal(pid, -child.pid);
    signals.push(signal);
    return true; // The original group remains observable, not a cleanup ACK.
  };
  const run: Watchdog = Function('fork', 'residentPhaseKinds', 'process', 'setTimeout', 'clearTimeout',
    `return (${source.slice(original.start, original.end)});`)(() => child, kinds, supervisor,
      (callback: () => void) => { timers.push(callback); return callback; }, () => {});
  let completed: WatchdogResult | undefined;
  const outcome = run('original.mjs', {report: value => reports.push(value)});
  outcome.then(value => { completed = value; });
  child.emit('message', {kind: 'native-resident-phase', phase: 'bundle-activated', line: 7});
  assert.equal(timers.length, 1);
  timers.shift()!(); // Original phase timeout, then its original KILL grace.
  assert.equal(timers.length, 1);
  timers.shift()!(); // Direct child's close notification has not arrived yet.
  assert.equal(completed, undefined);
  assert.deepEqual(signals, ['SIGTERM', 'SIGKILL']);
  child.emit('close', null, 'SIGKILL');
  await new Promise(resolve => setImmediate(resolve));
  assert(completed, 'closed child must settle after its already-dispatched force stop');
  assert.equal((completed as WatchdogResult).code, 124);
  assert.equal((completed as WatchdogResult).timedOut, true);
  assert.equal((completed as WatchdogResult).signal, 'SIGKILL');
  assert.deepEqual((completed as WatchdogResult).lastPhase, {phase: 'bundle-activated', line: 7});
  assert.deepEqual(reports.at(-1), {event: 'timeout', phase: 'bundle-activated',
    line: 7, cleanup: 'unconfirmed'});
  assert.equal(reports.some(value => value.cleanup === 'confirmed'), false);
});

test('Native Resident watchdog preserves natural success and ignores unselected diagnostic payloads', {timeout: 5000}, async t => {
  const f = await childFixture(t, `${phase('bundle-activated', 1)}
    process.send({kind:'native-resident-phase',phase:'unselected-payload',line:3,body:'never-forward'});
    ${phase('cleanup-calls-returned', 4)}process.exit(0);`);
  const reports: WatchdogObservation[] = [];
  const result = await supervise(f.script, {phaseTimeoutMilliseconds: 1000,
    report: value => reports.push(value)});
  assert.equal(result.code, 0);
  assert.equal(result.timedOut, false);
  assert.equal(reports.length, 2);
  assert.deepEqual(result.lastPhase, {phase: 'cleanup-calls-returned', line: 4});
  assert.equal(JSON.stringify(reports).includes('never-forward'), false);
});


test('Native Resident supervisor TERM stops only its owned group and remains nonzero', {timeout: 5000}, async t => {
  const f = await childFixture(t, `process.on('SIGTERM',()=>{});setInterval(()=>{},1000);${phase('bundle-activated', 1)}`);
  const wrapper = join(f.directory, 'supervisor.mjs');
  await writeFile(wrapper, `import{fork}from'node:child_process';
    const residentPhaseKinds=new Set(${JSON.stringify([...kinds])});
    const supervise=${source.slice(original.start, original.end)};
    const result=await supervise(${JSON.stringify(f.script)},{phaseTimeoutMilliseconds:1000,killGraceMilliseconds:100,
      report:value=>{if(value.event==='phase')process.send({armed:true});}});
    process.exitCode=result.code;if(process.connected)process.disconnect();`);
  const parent = fork(wrapper, [], {stdio: ['ignore', 'ignore', 'inherit', 'ipc']});
  const closed = once(parent, 'close');
  const [ready] = await once(parent, 'message');
  assert.equal(ready.armed, true);
  parent.kill('SIGTERM');
  const [code, signal] = await closed;
  assert.equal(code, 143);
  assert.equal(signal, null);
});


test('Native Resident reconciliation observer crash retains unknown evidence without a cleanup ACK', {timeout: 5000}, async t => {
  const declaration = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'crashResidentReconciliationObserver');
  assert(declaration);
  const crashObserver = Function('assert', `return (${source.slice(declaration.start, declaration.end)});`)(assert);
  const f = await childFixture(t, `import{writeFileSync}from'node:fs';
    writeFileSync(new URL('./unknown.txt',import.meta.url),'original unresolved allocation debt');
    process.on('SIGTERM',()=>{});setInterval(()=>{},1000);process.send({ready:true});`);
  const child = fork(f.script, [], {stdio: ['ignore', 'ignore', 'inherit', 'ipc']});
  const exited = once(child, 'exit');
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) {
      child.kill('SIGKILL');
      await exited;
    }
  });
  const [ready] = await once(child, 'message');
  assert.equal(ready.ready, true);
  const original = await readFile(join(f.directory, 'unknown.txt'));
  assert.equal(await crashObserver({child, exited}), undefined);
  assert.equal(child.signalCode, 'SIGKILL');
  assert.deepEqual(await readFile(join(f.directory, 'unknown.txt')), original);
  // No release/close response or physical resource observation was supplied.
});


test('Resident preparation timings preserve the exact original six producer calls and return values', () => {
  const declaration = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'timedResidentPreparation');
  assert(declaration, 'Resident prerequisite time must be separated from test execution');
  const records: PreparationTiming[] = []; let clock = 0;
  const timed = Function('performance', 'console', `return (${source.slice(declaration.start, declaration.end)});`)(
    {now: () => clock++}, {error: (line: string) => records.push(JSON.parse(line.slice('ACTQL_NATIVE_CI_PHASE '.length)))});
  for (const retainedConsumerMode of [false, true]) {
    const calls: {name: string; args: unknown[]}[] = [], originals = Array.from({length: 6}, () => ({}));
    const record = (name: string) => (...args: unknown[]) => {calls.push({name, args}); return originals[calls.length - 1];};
    const begin = source.indexOf('  const httpLibrary = '), end = source.indexOf('  const moonModule = ', begin);
    assert(begin >= 0 && end > begin);
    const values: readonly object[] = Function('timedResidentPreparation', 'prepareNativeResidentHttpLibrary',
      'prepareNativeResidentSite', 'execFileSync', 'prepareNativeRuntimeBundle',
      'prepareNativeRuntimeBundleLibraries', 'moon', 'repository', 'root', 'join', 'retainedConsumerMode',
      'nativeResidentPortableCoreBuildArgs',
      source.slice(begin, end) + '\nreturn [httpLibrary, executable, bundleTool, bundleLibraries];')(
      timed, record('http'), record('resident'), record('command'), record('bundle'), record('components'),
      '/selected/moon', '/original/source', '/owned/case', join, retainedConsumerMode,
      nativeResidentPortableCoreBuildArgs);
    assert.deepEqual(calls, [
      {name: 'http', args: []},
      {name: 'resident', args: ['/original/source', '/owned/case/resident-producer']},
      {name: 'command', args: ['/selected/moon', nativeResidentPortableCoreBuildArgs,
        {cwd: '/original/source', stdio: 'inherit'}]},
      {name: 'command', args: [process.execPath, ['scripts/build-runtime-packages.mjs',
        'coordinator-core', 'run-host-core', ...(retainedConsumerMode ? ['transfer-core'] : [])],
        {cwd: '/original/source', stdio: 'inherit'}]},
      {name: 'bundle', args: ['/original/source', '/owned/case/runtime-bundle-producer']},
      {name: 'components', args: ['/original/source', '/owned/case/runtime-bundle-components']},
    ]);
    for (const [index, value] of values.entries()) assert.strictEqual(value, originals[[0, 1, 4, 5][index]]);
  }
  assert.equal(records.length, 12);
  for (const offset of [0, 6]) assert.deepEqual(records.slice(offset, offset + 6),
    ['http-component', 'resident-command', 'portable-core-build', 'portable-owner-build', 'bundle-command', 'bundle-components']
      .map(phase => ({scope: 'resident-preparation', phase, milliseconds: 1, succeeded: true})));
});

test('Resident preparation timing retains original failure and never turns observer failure into execution failure', () => {
  const declaration = syntax.body.find(node => node.type === 'FunctionDeclaration' &&
    node.id!.name === 'timedResidentPreparation');
  assert(declaration);
  const records: PreparationTiming[] = [], original = new Error('Original producer failure'); let calls = 0;
  const create = (observe: (line: string) => unknown): (<T>(phase: string, operation: () => T) => T) => Function('performance', 'console', `return (${source.slice(declaration.start, declaration.end)});`)(
    {now: () => 10}, {error: observe});
  const timed = create(line => records.push(JSON.parse(line.slice('ACTQL_NATIVE_CI_PHASE '.length))));
  assert.throws(() => timed('portable-core-build', () => {calls++; throw original;}), error => error === original);
  assert.equal(calls, 1);
  assert.deepEqual(records, [{scope: 'resident-preparation', phase: 'portable-core-build', milliseconds: 0, succeeded: false}]);
  const broken = create(() => {throw new Error('Diagnostic sink failure');});
  assert.throws(() => broken('portable-core-build', () => {throw original;}), error => error === original);
  const value = {}; assert.strictEqual(broken('portable-core-build', () => value), value);
});
