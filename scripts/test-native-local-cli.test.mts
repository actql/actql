// Installed Native ingress and bounded Pure row-demand controls. Source
// execution, approval and full recovery remain separate acceptance subjects.
import assert from 'node:assert/strict';
import {spawnSync, type SpawnSyncReturns} from 'node:child_process';
import {createHash} from 'node:crypto';
import {cp, lstat, mkdir, readFile, readdir, truncate, unlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join, relative} from 'node:path';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {after, test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from './owned-scratch.mjs';
import {verifyNativeLocalCheckEnvironmentOriginal} from './test-native-local-source-result.mjs';
import {nativeLauncherEnvelope, nativeProjectAcceptanceObservations} from './native-cli-mock-scenario.mjs';
import {assertNativeLocalJournalUnchanged, inspectNativeLocalJournal} from './native-local-journal-observation.mjs';

type CheckInput = {document_id: string; kind: string; byte_length: number; revision: string};
type CheckOutcome = {version: string; outcome: string; report: {
  verdict: string; runnable: {verdict: string}; scope: {kind: string};
  inputs: CheckInput[]; reasons: {code: string}[];
}};
type NativePhase = {tag: number; begins: number; ends: number; active: number; unmatched_end: number};
type NativeCounter = {tag: number; name: string; count: number};
type ClosedStoreEntry = {dev: bigint; ino: bigint; mode: bigint; bytes: Buffer | null};

const executable=process.env.ACTQL_TEST_NATIVE_CLIENT_BINARY;
assert(executable && process.env.ACTQL_TEST_NATIVE_CLIENT_LAUNCHER,
  'Select the actual installed Native Local launcher and binary');
const scratch = await createOwnedScratch({parent: process.platform==='darwin'?'/private/tmp':tmpdir(), prefix: 'actql-native-local-cli-',
  label: 'Native Local CLI ingress'});
const project=join(scratch.path,'project');
const emptyPath = join(scratch.path, 'empty-path');
await mkdir(emptyPath);
console.log(`Native CLI binary sha256:${createHash('sha256').update(await readFile(executable)).digest('hex')}`);
// Only the installed launcher's actual initialization creates the Product,
// Account and runtime bindings. Program fixtures do not construct that context.
const initialized=runNative(['init','--template','source-free',project],scratch.path);
assert.equal(initialized.status,0,initialized.stderr);
assert.match(initialized.stdout,/^Local Host adopted; no Run has been admitted\./u);
const originalConfiguration=await readFile(join(project,'actql.config.json'));
const fixtures=fileURLToPath(new URL('./fixtures/native-local-cli',import.meta.url));
for(const name of await readdir(fixtures)) {
  if(name!=='actql.config.json') await cp(join(fixtures,name),join(project,name));
}
const originalEnvironment=await readFile(join(project,'environment.json'));
verifyNativeLocalCheckEnvironmentOriginal(originalEnvironment);
after(async()=>{
  assert.deepEqual(await readFile(join(project,'environment.json')),originalEnvironment);
  assert.deepEqual(await readFile(join(project,'actql.config.json')),originalConfiguration);
  scratch.passed();
});

function check(file: string, format = 'json', options: readonly string[] = [], global: readonly string[] = []) {
  const selection=global.length===0?[]:['--mode','local',...global];
  const args=[...selection,'check','--program-file',file,'--format',format,'--json',...options];
  return runNative(args);
}

function runNative(args: readonly string[],cwd=project,observations: NodeJS.ProcessEnv={}) {
  const launcher = process.env.ACTQL_TEST_NATIVE_CLIENT_LAUNCHER;
  const result = spawnSync(process.execPath,[launcher!,...args],
    {cwd,env:{PATH:emptyPath,LANG:'C',...observations},maxBuffer:65536,
      encoding: 'utf8', timeout: 15_000});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  return result;
}

for (const [file, format] of [['values.json', 'json'], ['literal.sql', 'sql']]) {
  test(`Native Local checks ${format} in its actual adopted Host without admitting a Run`, async () => {
    const result = check(file, format);
    assert.equal(result.status, 0, result.stderr);
    const report: CheckOutcome = JSON.parse(result.stdout);
    assert.equal(report.version,'actql-check-outcome/0.1');
    assert.equal(report.outcome,'completed');
    assert.equal(report.report.verdict,'verified');
    assert.equal(report.report.runnable.verdict,'yes');
    assert.equal(report.report.scope.kind,'bound_input');
    const input=report.report.inputs.find(value=>value.document_id===(format==='json'?'program':'source'));
    assert.equal(input!.byte_length,(await readFile(join(project,file))).length);
    assert.match(input!.revision,/^rev:[0-9a-f]{64}$/u);
    for(const key of ['run','verified','programDefinitionCid','parameterValuesCid'])
      assert.equal(Object.hasOwn(report,key),false,key);
  });
}

test('Native Local rejects wrong text form without a JSON fallback', async () => {
  const result = check('values.json', 'aql-text');
  assert.equal(result.status, 1);
  const outcome: CheckOutcome=JSON.parse(result.stdout);
  assert.equal(outcome.version,'actql-check-outcome/0.1');
  assert.equal(outcome.outcome,'completed');
  assert.equal(outcome.report.verdict,'invalid');
  const source=outcome.report.inputs.find(input=>input.document_id==='source');
  assert.equal(source!.kind,'text');
  assert.equal(source!.byte_length,(await readFile(join(project,'values.json'))).length);
  assert.match(source!.revision,/^rev:[0-9a-f]{64}$/u);
  assert.equal(outcome.report.inputs.some(input=>input.document_id==='program'),false);
  assert(outcome.report.reasons.some(reason=>reason.code==='query_syntax_invalid'));
});

test('Native Local never switches to a Remote endpoint', () => {
  const result = check('values.json', 'json', [], ['--endpoint', 'https://127.0.0.1:1/']);
  assert.equal(result.status, 1);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /Local mode cannot use Remote connection options/u);
});

test('Native Remote refuses a Local cancellation Submission binding before transport setup', () => {
  for (const operation of ['lookup-cancellation', 'cancel']) {
    const options = operation === 'cancel' ? ['--operation-attempt-id', 'original-invocation'] : [];
    const result = runNative(['--mode', 'remote', operation, '--ref-file', 'absent-run.json',
      '--submission-ref-file', 'absent-submission.json', '--cancel-id', 'original', '--expected-revision', '0', ...options]);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /Original Local submission binding is unavailable in Remote mode/u);
  }
});

test('Native Remote refuses Local original-delivery bindings before transport setup', () => {
  const common = ['--mode', 'remote', 'delivery-attempt', '--ref-file', 'absent-run.json',
    '--result-name', 'answer', '--attempt-id', 'original'];
  for (const [options, reason] of [
    [['--submission-ref-file', 'absent-submission.json'], /Original Local submission binding is unavailable in Remote mode/u],
    [['--purpose', 'cli-read'], /Explicit Local delivery purpose is unavailable in Remote mode/u],
  ] as const) {
    const result = runNative([...common, ...options]);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, reason);
  }
});

test('Native Local retains parameter values and distinguishes wrong type', async () => {
  await writeFile(join(project, 'parameter.sql'), 'SELECT @message AS message\n');
  await writeFile(join(project, 'declarations.json'), JSON.stringify({message: {type: 'string'}}));
  const revisions = [];
  for (const [index, value] of ['e\u0301', 'é', '\r', '\n', '\r\n'].entries()) {
    const name = `parameters-${index}.json`;
    const original=Buffer.from(JSON.stringify({message:value}));
    await writeFile(join(project,name),original);
    const result = check('parameter.sql', 'sql', ['--parameter-declarations-file', 'declarations.json',
      '--parameters-file', name]);
    assert.equal(result.status, 0, result.stderr);
    const outcome: CheckOutcome=JSON.parse(result.stdout);
    assert.equal(outcome.outcome,'completed');assert.equal(outcome.report.verdict,'verified');
    const input=outcome.report.inputs.find(value=>value.document_id==='parameters');
    assert.equal(input!.byte_length,original.length);assert.match(input!.revision,/^rev:[0-9a-f]{64}$/u);
    revisions.push(input!.revision);
    assert.deepEqual(await readFile(join(project,name)),original);
    assert.equal(result.stdout.includes('message'), false);
  }
  assert.equal(revisions.length,5); // Per-command HMAC revisions are opaque, not deterministic value CIDs.
  await writeFile(join(project, 'wrong-type.json'), '{"message":null}');
  const wrong = check('parameter.sql', 'sql', ['--parameter-declarations-file', 'declarations.json',
    '--parameters-file', 'wrong-type.json']);
  assert.equal(wrong.status, 1);
  const invalid: CheckOutcome=JSON.parse(wrong.stdout);
  assert.equal(invalid.outcome,'completed');assert.equal(invalid.report.verdict,'invalid');
  assert(invalid.report.reasons.some(reason=>reason.code==='supplied_value_type_mismatch'));
});

test('Native Local rejects legacy Environment overrides before Product startup', async () => {
  // Public Project configuration cannot replace the Product's Environment.
  // Exact wire/CID mismatch admission is covered at the typed Native boundary
  // in local_command_configuration_wbtest.mbt, not by this schema rejection.
  const rejected=join(scratch.path,'legacy-environment-project');
  await mkdir(rejected);
  const configuration=Buffer.from(JSON.stringify({version:'actql-config/0.1',
    state_dir:'./uncreated-state',native:{check_environment:{file:'absent-environment.json',
      evidence_bundle_cid:`sha256:${'0'.repeat(64)}`}}}));
  const path=join(rejected,'actql.config.json');
  await writeFile(path,configuration);
  const result=runNative(['--mode','local','--config',path,'check',
    '--program-file','absent-program.json','--format','json','--json'],rejected);
  assert.equal(result.status, 1);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /InvalidProjectConfiguration/u);
  assert.deepEqual(await readFile(path),configuration);
  assert.deepEqual(await readdir(rejected),['actql.config.json']);
});

test('Native Local refuses duplicate configuration fields', async () => {
  await writeFile(join(project, 'duplicate.json'),
    '{"version":"actql-config/0.1","version":"actql-config/0.1","native":{}}');
  const result=runNative(['--mode','local','--config',join(project,'duplicate.json'),
    'check','--program-file','values.json','--format','json','--json']);
  assert.equal(result.status, 1);
  assert.equal(result.stdout, '');
  assert.match(result.stderr,/InvalidProjectConfiguration/u);
});

test('Native Local human preparation output does not claim Run acceptance', () => {
  const result=runNative(['check','--program-file','values.json','--format','json']);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout,/^ActQL CHECK\nValidation: Valid\nRunnable: yes\nScope: bound input\n/u);
  assert(result.stdout.includes('No Run started; no provider calls.'));
  assert.doesNotMatch(result.stdout,/sha256:|ctx:|rev:|"outcome"|"id"/u);
});

function observedResultCommand(args: readonly string[]) {
  const original = runNative(args, project, {
    ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1',
  });
  assert.equal(original.status, 0, original.stderr);
  const child = nativeLauncherEnvelope(original.stderr, 'required').native;
  const [observation, ...others] = nativeProjectAcceptanceObservations(child);
  assert.equal(others.length, 0);
  assert.equal(observation.events.length, 0);
  const rows = child.trimEnd().split('\n');
  const phases = new Map<number, NativePhase>(rows.filter(line => line.startsWith('ACTQL_NATIVE_PHASE '))
    .map(line => JSON.parse(line.slice('ACTQL_NATIVE_PHASE '.length)))
    .map((phase: NativePhase) => [phase.tag, phase]));
  const close = phases.get(5)!;
  assert.deepEqual([close.begins, close.ends, close.active, close.unmatched_end], [1, 1, 0, 0]);
  const compiled = rows.filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
    .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)))
    .find((counter: NativeCounter) => counter.name === 'request_program_compile_calls');
  return {stdout: original.stdout, pid: observation.pid,
    submissions: phases.get(22)!.begins, compilation: compiled.count};
}

const originalRunIds = new Set<string>();
for (const [suffix, description] of [
  ['fresh', 'first fresh'],
  ['another-fresh', 'second fresh'],
  ['explicit', 'explicit'],
]) {
  test(`Native Local observes one original ${description} Values Run across process exits`, async () => {
    const explicit = suffix === 'explicit';
    const file = `saved-values-${suffix}.json`;
    await cp(join(project, 'values.json'), join(project, file));
    const args = ['run', file, '--format', 'json', '--json'];
    let reference: {nonce: string} | undefined;
    const referenceFile = 'saved-values-reference.json';
    if (explicit) {
      const issued = runNative(['new-submission', '--request-id', 'saved-values-explicit']);
      assert.equal(issued.status, 0, issued.stderr);
      reference = JSON.parse(issued.stdout);
      await writeFile(join(project, referenceFile), issued.stdout, {mode: 0o600, flag: 'wx'});
      args.push('--submission-ref-file', referenceFile, '--operation-attempt-id', 'first-values-run');
      const refused = runNative([...args, '--request-id', 'different-saved-nonce']);
      assert.equal(refused.status, 1, refused.stderr);
      assert.equal(refused.stdout, '');
      assert.match(refused.stderr, /LocalSubmissionIdentityMismatch/u);
      const untouched = runNative(['lookup-submission', '--submission-ref-file', referenceFile]);
      assert.equal(untouched.status, 0, untouched.stderr);
      const unaccepted = JSON.parse(untouched.stdout);
      assert.equal(unaccepted.history, 'unresolved');
      assert.deepEqual(unaccepted.submissionRef, reference);
      assert.equal(Object.hasOwn(unaccepted, 'runDefinitionCid'), false);
      args.push('--request-id', reference!.nonce);
      const foreignRoot = join(scratch.path, 'foreign-reference');
      const foreignArgs = ['--mode', 'local', '--state-dir', foreignRoot, '--input-root', project];
      const adopted = runNative([...foreignArgs, 'adopt', '--json'], scratch.path);
      assert.equal(adopted.status, 0, adopted.stderr);
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const foreignJournal = join(foreignRoot, stateDirectory, journalDatabaseFile);
      const beforeForeign = inspectNativeLocalJournal(foreignJournal);
      const foreign = runNative([...foreignArgs, ...args], scratch.path);
      assert.equal(foreign.status, 1, foreign.stderr);
      assert.equal(foreign.stdout, '');
      assert.match(foreign.stderr, /LocalHostAdoptionRefused/u);
      assertNativeLocalJournalUnchanged(beforeForeign, inspectNativeLocalJournal(foreignJournal),
        'A foreign original cannot add or change Submission, Run or Publication records');
      const stillUnaccepted = runNative(['lookup-submission', '--submission-ref-file', referenceFile]);
      assert.equal(stillUnaccepted.status, 0, stillUnaccepted.stderr);
      assert.deepEqual(JSON.parse(stillUnaccepted.stdout), unaccepted);
    }
    const run = observedResultCommand(args);
    assert.equal(run.compilation, 1);
    const state = JSON.parse(run.stdout);
    assert.equal(state.version, 'actql-run-state/0.1');
    assert.equal(state.status, 'succeeded');
    assert(!originalRunIds.has(state.run_id), 'Each accepted invocation owns its own Run');
    originalRunIds.add(state.run_id);
    assert.deepEqual(Object.keys(state.result_availability), ['answer']);
    await unlink(join(project, file));

    const pids = new Set([run.pid]);
    let revision = state.revision;
    for (const options of [[], ['--watch', '--until', 'final', '--timeout', '30s']]) {
      const status = observedResultCommand(['status', state.run_id, ...options, '--json']);
      assert(!pids.has(status.pid), 'Status must use a fresh Native process');
      pids.add(status.pid);
      assert.deepEqual([status.submissions, status.compilation], [0, 0]);
      const observed = JSON.parse(status.stdout);
      assert.equal(observed.version, state.version);
      assert.equal(observed.run_id, state.run_id);
      assert.equal(observed.status, state.status);
      assert(observed.revision >= revision, 'The original Run revision cannot regress');
      revision = observed.revision;
      assert.equal(observed.result_availability.answer.state, 'available');
      assert.equal(observed.result_availability.answer.reason, 'confirmed_present');
    }
    if (explicit) {
      const selected = runNative(['lookup-submission', '--submission-ref-file', referenceFile]);
      assert.equal(selected.status, 0, selected.stderr);
      const retained = JSON.parse(selected.stdout);
      assert.deepEqual(retained.submissionRef, reference);
      assert.equal(retained.history, 'retained');
      assert.match(retained.intentCid, /^sha256:[0-9a-f]{64}$/u);
      assert.match(retained.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
    }
    for (let repeat = 0; repeat < 2; repeat++) {
      const result = observedResultCommand(['result', state.run_id, '--format', 'jsonl']);
      assert(!pids.has(result.pid), 'Result must use a fresh Native process');
      pids.add(result.pid);
      assert.deepEqual([result.submissions, result.compilation], [0, 0]);
      assert.deepEqual(result.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), [{id: 2}, {id: 1}]);
    }
  });
}

test('Native Local names implicit SQL and AQL Results main across process exits', async () => {
  for (const [file, format, query, id] of [
    ['implicit-result.sql', 'sql', 'SELECT 19 AS id', 19],
    ['implicit-result.aql', 'aql-text', 'SELECT 23 AS id |> SELECT id', 23],
  ] as const) {
    await writeFile(join(project, file), query, {mode: 0o600, flag: 'wx'});
    const run = observedResultCommand(['run', file, '--format', format, '--json']);
    const state = JSON.parse(run.stdout);
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(Object.keys(state.result_availability), ['main']);
    await unlink(join(project, file));

    const saved = observedResultCommand(['result', state.run_id, '--result', 'main', '--format', 'jsonl']);
    assert.notEqual(saved.pid, run.pid);
    assert.deepEqual([saved.submissions, saved.compilation], [0, 0]);
    assert.deepEqual(JSON.parse(saved.stdout), {id});
    const missing = runNative(['result', state.run_id, '--result', 'answer', '--format', 'jsonl']);
    assert.equal(missing.status, 1, missing.stderr);
    assert.equal(missing.stdout, '');
    assert.match(missing.stderr, /^actql-native-client: LocalResultNotDeclared\b/u);
  }
});

for (const [operation, query, id] of [
  ['sql', 'SELECT 19 AS id', 19],
  ['aql', 'SELECT 23 AS id |> SELECT id', 23],
] as const) {
  test(`Native Local delivers the original ${operation} quick Result through the installed command`, () => {
    const result = observedResultCommand([operation, query, '--format', 'jsonl']);
    assert.equal(result.compilation, 1);
    assert.deepEqual(result.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), [{id}]);
  });
}

test('Native Local shares external declarations across file and inline SQL and AQL Run input', async () => {
  const source = 'SELECT @message AS message\n';
  const file = 'parameterized-run.sql';
  await writeFile(join(project, file), source, {flag:'wx'});
  await writeFile(join(project, 'run-declarations.json'), JSON.stringify({message: {type: 'string'}}), {flag:'wx'});
  await writeFile(join(project, 'run-parameters.json'), JSON.stringify({message: 'preserved parameter'}), {flag:'wx'});
  for (const format of ['sql', 'aql', 'aql-text']) {
    const nonce = 'declared-program-' + format;
    const reference = runNative(['new-submission', '--request-id', nonce]);
    assert.equal(reference.status, 0, reference.stderr);
    const refFile = nonce + '.json';
    await writeFile(join(project, refFile), reference.stdout, {flag:'wx', mode:0o600});
    const options = ['--format', format, '--parameter-declarations-file', 'run-declarations.json',
      '--params', 'run-parameters.json', '--request-id', nonce, '--submission-ref-file', refFile,
      '--operation-attempt-id', nonce + '-submit', '--json'];
    const first = observedResultCommand(['run', '--program-file', file, ...options]);
    const replay = observedResultCommand(['run', '--source', source, ...options]);
    const saved = JSON.parse(first.stdout);
    const observed = JSON.parse(replay.stdout);
    assert.equal(saved.status, 'succeeded');
    assert.equal(saved.control.physical_stop, 'confirmed');
    assert.equal(observed.run_id, saved.run_id);
    assert.equal(observed.status, saved.status);
    assert.equal(observed.control.physical_stop, saved.control.physical_stop);
    assert.notEqual(first.pid, replay.pid);
    assert.deepEqual([replay.submissions, replay.compilation], [0, 0]);
    const result = observedResultCommand(['result', saved.run_id, '--format', 'jsonl']);
    assert.notEqual(result.pid, replay.pid);
    assert.deepEqual([result.submissions, result.compilation], [0, 0]);
    assert.deepEqual(JSON.parse(result.stdout), {message: 'preserved parameter'});
  }
});

test('Native Local rejects retired Program command lines before opening a Host', () => {
  for (const args of [
    ['start', '--program-file', 'values.json'],
    ['aql', '--program-file', 'literal.sql', '--format', 'sql'],
    ['aql', 'SELECT 1', '--request-name', 'retired-submission'],
  ]) {
    const result = runNative(args);
    assert.equal(result.status, 2, result.stderr);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /start|program-file|request-name/u);
  }
});

// These are the independently authored 101/1000-row controls used by the
// compilation/explain whitebox case, now driven through the actual CLI Host.
for (const count of [101,1000]) {
  test(`Native Local explains and publishes all authored ${count} rows within original read bounds`, async()=>{
    const document={version:'actql/0.1',id:'cli-static-chain',stages:[{id:'main',inputs:{},
      steps:[{values:{schema:{id:{type:'number',nullable:false}},
        rows:Array.from({length:count},(_,id)=>({id}))},as:'original'},
        {from:'original',filter:'id > 1',as:'filtered'},
        {from:'filtered',select:['id'],as:'selected'}],
      results:{rows:{from:'selected',fields:['id']}}}],
      results:{answer:{from:{stage:'main',result:'rows'}}}};
    const file=`authored-${count}.json`;
    await writeFile(join(project,file),JSON.stringify(document));
    const success=(result: SpawnSyncReturns<string>)=>{assert.equal(result.status,0,result.stderr);return JSON.parse(result.stdout);};
    const explanation=success(runNative(['explain','--program-file',file,'--format','json','--json']));
    assert.equal(explanation.version,'actql-plan-view/0.1');
    assert.equal(explanation.provider_io,0);
    const state=success(runNative(['run',file,'--format','json','--json']));
    assert.equal(state.version,'actql-run-state/0.1');
    assert.equal(state.status,'succeeded');assert.equal(typeof state.run_id,'string');
    const delivered=runNative(['result',state.run_id,'--result','answer','--format','jsonl']);
    assert.equal(delivered.status,0,delivered.stderr);
    assert(Buffer.byteLength(delivered.stdout)<=65536);
    assert.deepEqual(delivered.stdout.trimEnd().split('\n').map(line=>JSON.parse(line)),
      Array.from({length:count-2},(_,index)=>({id:index+2})));
  });
}


// The same installed ordinary initial Read must refuse its explicit budget
// before constructing an oversized Project body or admitting a Run. This is
// distinct from small schema refusals and from pure constructor DATA tests.
test('Native Local initial Read refuses an oversized Project and completes its first cleanup', async () => {
  const rejected=join(scratch.path,'initial-read-budget-refusal');
  await mkdir(rejected);
  const configuration=Buffer.concat([Buffer.alloc(4*1024*1024,32),originalConfiguration]);
  await writeFile(join(rejected,'actql.config.json'),configuration);
  await writeFile(join(rejected,'original.sql'),'SELECT 0 AS n\n');
  const result=runNative(['check','--program-file','original.sql','--format','sql','--json'],rejected,
    {ACTQL_NATIVE_TIMINGS:'1',ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS:'1'});
  assert.equal(result.status,1);assert.equal(result.stdout,'');
  assert.match(result.stderr,/ProjectConfigurationReadUnavailable/u);
  // The launcher owns its timing trailer; it is not a Native child event.
  // Validate that envelope before checking the complete child diagnostics.
  const child=nativeLauncherEnvelope(result.stderr,'required').native;
  const rows=child.trimEnd().split('\n').filter(line=>line.startsWith('ACTQL_NATIVE_'));
  const groups=nativeProjectAcceptanceObservations(rows.join('\n')+'\n');
  assert.equal(groups.length,1);
  const values=(prefix: string): (NativePhase & NativeCounter)[]=>rows.filter(line=>line.startsWith(prefix)).map(line=>JSON.parse(line.slice(prefix.length)));
  const close=values('ACTQL_NATIVE_PHASE ').find(value=>value.tag===5);
  assert(close);assert.equal(close.begins,1);assert.equal(close.ends,1);
  assert.equal(close.active,0);assert.equal(close.unmatched_end,0);
  for(const tag of [27,66,67,68,69]){
    const selected=values('ACTQL_NATIVE_COUNTER ').filter(value=>value.tag===tag);
    assert.equal(selected.length,1);assert.equal(selected[0].count,0);
  }
  assert.equal(result.stderr.includes('CleanupPending'),false);
  assert.deepEqual((await readdir(rejected)).sort(),['actql.config.json','original.sql']);
  assert.deepEqual(await readFile(join(rejected,'actql.config.json')),configuration);
});

test('Native Local refuses an interrupted first adoption and preserves the combined Store', async () => {
  const interrupted = join(scratch.path, 'interrupted-adoption');
  const separate = join(scratch.path, 'separate-adoption');
  const {storeLocation, combinedStore, publicationStore} = localSqliteFormat;
  const journal = join(storeLocation.stateDirectory, storeLocation.journalDatabaseFile);
  const publication = join(publicationStore.resultsDirectory, publicationStore.databaseFile);
  const initializing = join(storeLocation.stateDirectory, 'journal-initializing.json');
  const custody = join(storeLocation.stateDirectory, 'journal-custody.json');
  const stateArgs = (path: string) => ['--mode', 'local', '--state-dir', path];
  const adopt = (path: string) => {
    const result = runNative([...stateArgs(path), 'adopt', '--json'], scratch.path);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(JSON.parse(result.stdout).kind, 'local_host_adopted');
  };
  async function inventory(root: string) {
    const entries = await readdir(root, {recursive: true, withFileTypes: true});
    const files = new Map<string, ClosedStoreEntry>();
    for (const entry of entries) {
      const path = join(entry.parentPath, entry.name);
      const {dev, ino, mode} = await lstat(path, {bigint: true});
      assert(entry.isDirectory() || entry.isFile(), path);
      files.set(relative(root, path), {dev, ino, mode,
        bytes: entry.isFile() ? await readFile(path) : null});
    }
    return files;
  }
  adopt(interrupted);
  const committed = await inventory(interrupted);
  assert.equal(committed.get(journal)!.bytes!.readUInt32BE(68), combinedStore.applicationId);
  assert.equal(committed.has(publication), false);
  assert.deepEqual(committed.get(initializing)!.bytes, committed.get(custody)!.bytes);
  assert(![...committed.keys()].some(name => /-(?:wal|shm|journal)$/u.test(name)));

  // Keep the original custody records and inode with an incomplete database.
  await truncate(join(interrupted, journal), 0);
  const before = await inventory(interrupted);
  const expected = new Map(committed);
  expected.set(journal, {...committed.get(journal)!, bytes: Buffer.alloc(0)});
  assert.deepEqual(before, expected);

  for (const args of [['sql', 'SELECT 1 AS n', '--format', 'jsonl'], ['adopt', '--json']]) {
    const result = runNative([...stateArgs(interrupted), ...args], scratch.path,
      {ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1'});
    assert.equal(result.status, 1, result.stderr);
    assert.equal(result.stdout, '');
    const {native} = nativeLauncherEnvelope(result.stderr, 'required');
    const [diagnostic, ...rows] = native.trimEnd().split('\n');
    assert.match(diagnostic, /Use a new, unused --state-dir\./u);
    assert.match(diagnostic, /^actql-native-client: LocalCommandPreparationUnavailable:retained-installation:adoption\b/u);
    assert.equal(nativeProjectAcceptanceObservations(rows.join('\n') + '\n').length, 1);
    const prefix = 'ACTQL_NATIVE_COUNTER ';
    const opens = rows.filter(line => line.startsWith(prefix))
      .map(line => JSON.parse(line.slice(prefix.length))).filter(row => row.tag === 0);
    assert.deepEqual(opens, [{tag: 0, name: 'sqlite_open_calls', count: 0}]);
    assert.deepEqual(await inventory(interrupted), before);
  }

  adopt(separate);
  const recovered = await inventory(separate);
  assert.equal(recovered.get(journal)!.bytes!.readUInt32BE(68), combinedStore.applicationId);
  assert.equal(recovered.has(publication), false);
  assert.notDeepEqual([recovered.get(journal)!.dev, recovered.get(journal)!.ino],
    [before.get(journal)!.dev, before.get(journal)!.ino]);
  assert.deepEqual(await inventory(interrupted), before);
});
