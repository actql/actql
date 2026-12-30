import assert from 'node:assert/strict';
import {test, type TestContext} from 'node:test';
import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, access, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {nativeDefaultNumericQueries, observeNativeDefaultNumericQueries, observeNativeFileSourceNumeric,
  nativeDefaultUnionCases, observeNativeDefaultUnionMetadata, observeNativeFileTaskBoundary}
  from './test-native-cli-source-free-install.mjs';
import {nativeUnionRowCases, nativeUnionRowSql, observeNativeUnionRows,
  observeNativeUnionRowPolicy} from './native-cli-union-rows.mjs';


type CommandArgs = readonly string[];
type UnionRowCase = typeof nativeUnionRowCases[number];
type NumericQuery = typeof nativeDefaultNumericQueries[number];
type UnionCase = typeof nativeDefaultUnionCases[number];
type ExpectedCli = Parameters<typeof observeNativeDefaultNumericQueries>[0]['cli'];
type UnionPolicyCli = Parameters<typeof observeNativeUnionRowPolicy>[0]['cli'];
type LogicalPort = {port_id: string; role: string; source: {
  kind: string; step_id?: string; output_port_id?: string;
}} & Record<string, unknown>;
type LogicalStep = {step_id: string; names: string[]; ports: LogicalPort[];
  key: {occurrence: {operation_ordinal: number} & Record<string, unknown>} & Record<string, unknown>;
} & Record<string, unknown>;
type LogicalOutput = {step: string; output: string};
type CommandFailure = Error & {code?: string};

// Explicit command ports qualify the new acceptance oracle, not Native ABI,
// physical cleanup or the repaired installed product.
async function unionRowsFixture(t: TestContext, fault?: string) {
  const root = await mkdtemp(join(tmpdir(), 'native-union-rows-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const project = join(root, 'ordinary-union-rows');
  const runs = new Map<string, {file: string; entry: UnionRowCase; values: number[]}>();
  const calls: {args: CommandArgs; cwd: string; code: number}[] = [];
  let pid = 100;
  const reply = (stdout: string) => ({stdout, code: 0, signal: null, sourceFreeWork: {pid: ++pid},
    stderr: 'ACTQL_NATIVE_PHASE ' + JSON.stringify({tag: 5, begins: 1,
      ends: fault === 'close' ? 0 : 1, active: 0, unmatched_end: 0}) + '\n' +
      'ACTQL_NATIVE_LAUNCHER_TIMINGS {"units":"nanoseconds","preparation":0,"child":0,"total":0}\n'});
  const cli = async (args: CommandArgs, cwd: string, code = 0) => {
    calls.push({args, cwd, code});
    const [operation, file] = args;
    if (operation === 'init') {
      assert.equal(cwd, root);
      assert.deepEqual(args, ['init', '--template', 'source-free', project]);
      await mkdir(project); await writeFile(join(project, 'actql.config.json'), '{}\n');
      return reply('');
    }
    assert.equal(cwd, project);
    if (operation === 'sql') {
      if (file === 'SELECT )') {
        assert.equal(code, 1); assert(args.includes('--json'));
        return {stdout: '', stderr: '{"code":"ACTQL_E_PROGRAM_INVALID"}', code: 1, signal: null};
      }
      assert.equal(file, 'SELECT 9821 AS n'); return reply('{"n":9821}\n');
    }
    if (operation === 'check' || operation === 'run') {
      const entry = nativeUnionRowCases.find(value =>
        file === `union-${value.form}-${value.branches}-${value.duplicates ? 'duplicates' : 'unique'}.sql`);
      assert(entry);
      const sql = await readFile(join(cwd, file), 'utf8');
      const values = [...sql.matchAll(/SELECT ([0-9]+) AS n/gu)].map(match => Number(match[1]));
      assert.equal(values.length, entry.branches);
      assert.equal(sql.match(/UNION ALL/gu)!.length, entry.branches - 1);
      assert.equal(sql.startsWith('WITH'), entry.form === 'cte');
      if (operation === 'check') return reply(JSON.stringify({outcome: 'completed',
        report: {verdict: 'verified', runnable: {verdict: 'yes'}}}));
      assert(![...runs.values()].some(value => value.file === file), 'No replacement submission');
      const runId = `run-${runs.size}`;
      runs.set(runId, {file, entry, values});
      return reply(JSON.stringify({version: 'actql-run-state/0.1', status: 'succeeded', run_id: runId}));
    }
    assert.equal(operation, 'result');
    const original = runs.get(file); assert(original);
    let values = [...original.values], cold = false;
    try {await access(join(cwd, original.file));} catch (error) {assert.equal((error as CommandFailure).code, 'ENOENT'); cold = true;}
    if (fault === 'late-row' && original.entry.branches === 25) values[values.length - 1] += 100;
    if (fault === 'duplicate' && original.entry.duplicates) values.pop();
    if (fault === 'cold' && cold) values[0] += 100;
    if (args.at(-1) === 'csv') return reply((fault === 'csv-header' ? '"foreign"' : fault === 'csv-unquoted-header' ? 'n' : fault === 'csv-extra-column' ? '"n","other"' : '"n"') + '\n' + values.map(n =>
      fault === 'csv-null' && n === 0 ? '' : n).join('\n') + '\n');
    return reply(values.map(n => JSON.stringify(fault === 'schema' ? {foreign: n} : {n})).join('\n') + '\n');
  };
  return {root, cli, runs, calls};
}

test('UNION row oracle requires direct and CTE 10/11/24/25/40 complete values and duplicates', async t => {
  assert.deepEqual(nativeUnionRowCases[0].rows, [0,1,2,3,4,5,6,7,8,9].map(n => ({n})));
  assert.deepEqual(nativeUnionRowCases[1].rows, [0,1,2,0,1,2,0,1,2,0].map(n => ({n})));
  assert(!nativeUnionRowSql(nativeUnionRowCases[0]).startsWith('WITH'));
  const fixture = await unionRowsFixture(t);
  const result = await observeNativeUnionRows(fixture);
  assert.equal(result.cases.length, 20); assert.equal(fixture.runs.size, 20);
  assert.deepEqual([...new Set(result.cases.map(value => value.branches))], [10,11,24,25,40]);
  assert(result.cases.every(value => value.firstCloseObserved && value.coldSavedWithoutInput && value.recoveredAfterInvalidQuery));
  assert.equal(fixture.calls.filter(value => value.args[0] === 'init').length, 1);
});
for (const fault of ['late-row', 'duplicate', 'schema', 'close', 'cold', 'csv-null', 'csv-header', 'csv-unquoted-header', 'csv-extra-column']) {
  test(`UNION row oracle refuses ${fault} without replacing the original`, async t => {
    const fixture = await unionRowsFixture(t, fault);
    await assert.rejects(observeNativeUnionRows(fixture));
    assert.equal(fixture.calls.filter(value => value.args[0] === 'run').length, fixture.runs.size);
  });
}

for (const fault of [null, 'generic', 'static', 'partial', 'empty', 'cold', 'restart', 'saved', 'recovery', 'check']) {
  test(`UNION row-policy oracle ${fault ? `refuses ${fault}` : 'retains typed runtime failure and prior Saved'}`, async t => {
    const project = await mkdtemp(join(tmpdir(), 'native-union-row-policy-oracle-'));
    t.after(() => rm(project, {recursive: true, force: true}));
    let unionAttempts = 0, priorReads = 0;
    const failed = {version: 'actql-run-state/0.1', run_id: 'sha256:' + '1'.repeat(64), status: 'failed',
      control: {physical_stop: 'confirmed'}, result_available: false,
      result_availability: {main: {state: 'unavailable', reason: 'not_published'}},
      terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication: cause=rows.row_limit.'}};
    const records = [{namespace: 'client_runs', record_key: 'original-one-row'}];
    const readRecords = () => records.slice();
    const cli = async (args: CommandArgs, cwd: string, code = 0) => {
      assert.equal(cwd, project);
      if (args[0] === 'run') {
        if (args[1] === 'union-before.sql') {
          assert.equal(code, 0);
          assert.equal(await readFile(join(project, args[1]), 'utf8'), 'SELECT 79 AS n');
          return {stdout: JSON.stringify({status: 'succeeded', run_id: 'original-one-row'})};
        }
        unionAttempts += 1;
        assert.equal(code, 1);
        assert.equal(await readFile(join(project, args[1]), 'utf8'), 'SELECT 0 AS n UNION ALL SELECT 1 AS n');
        records.push({namespace: 'client_runs', record_key: 'refused-run'},
          {namespace: 'client_submitted_intents', record_key: failed.run_id});
        return {code: 1, pid: 421, stdout: fault === 'partial' ? '{"n":0}\n' : fault === 'empty' ? '' : JSON.stringify(failed), signal: null,
          stderr: JSON.stringify({code: fault === 'generic' ? 'ACTQL_E_COMMAND_FAILED' :
            fault === 'static' ? 'ACTQL_E_PROGRAM_INVALID' : 'ACTQL_E_EXECUTION_LIMIT',
          message: 'Local row execution exceeded its admitted row or workspace limit.'})};
      }
      if (args[0] === 'check') {
        assert.equal(code, 0);
        return {stdout: JSON.stringify({outcome: 'completed', report: {
          verdict: 'verified', runnable: {verdict: fault === 'check' ? 'no' : 'yes'}}})};
      }
      if (args[0] === 'result') {
        assert.deepEqual(args, ['result', 'original-one-row', '--format', 'jsonl']);
        priorReads += 1;
        if (priorReads === 2) await assert.rejects(readFile(join(project, 'union-before.sql')), {code: 'ENOENT'});
        return {stdout: fault === 'saved' && priorReads === 2 ? '{"n":78}\n' : '{"n":79}\n'};
      }
      if (args[0] === 'status') {
        assert.equal(code, 0);
        assert.deepEqual(args, ['status', failed.run_id, '--json']);
        await assert.rejects(readFile(join(project, 'union-low.sql')), {code: 'ENOENT'});
        if (fault === 'restart') records.push({namespace: 'client_run_execution_decisions', record_key: 'unexpected-replay'});
        return {code: 0, signal: null, pid: 422, stdout: JSON.stringify(fault === 'cold' ? {...failed, status: 'running'} : failed)};
      }
      assert.deepEqual(args, ['sql', 'SELECT 83 AS n', '--format', 'jsonl']);
      return {stdout: fault === 'recovery' ? '{"n":84}\n' : '{"n":83}\n'};
    };
    if (fault) await assert.rejects(observeNativeUnionRowPolicy({project, readRecords, cli: cli as UnionPolicyCli}));
    else {
      const observed = await observeNativeUnionRowPolicy({project, readRecords, cli: cli as UnionPolicyCli});
      assert.deepEqual(observed.recoveryRows, [{n: 83}]);
      assert.equal(observed.classification, 'runtime-row-or-workspace-limit');
      assert.equal(observed.priorSavedAfterRefusal, true);
      assert.equal(observed.publicFailureStateReturned, true);
      assert.equal(observed.coldSavedFailure, true);
      assert.equal(observed.coldAddedRuns, 0);
      assert.equal(unionAttempts, 1);
      assert.equal(observed.sameParentBudgetRefusal, 'not-tested');
      assert.equal(observed.recoveryFirstCloseObserved, false);
      assert.equal(observed.physicalAckIndependentlyObserved, false);
    }
  });
}

// Explicit command ports exercise the acceptance oracle, not Native execution.
async function numericFixture(t: TestContext, fault?: string) {
  const project = await mkdtemp(join(tmpdir(), 'native-default-numeric-oracle-'));
  t.after(() => rm(project, {recursive: true, force: true}));
  const ordinary = join(project, 'numeric-cases', 'ordinary');
  const runs = new Map<string, NumericQuery>(), hosts = new Map<string, number>();
  const calls: CommandArgs[] = [], saved: string[] = [];
  const cli = async (args: CommandArgs, cwd: string) => {
    calls.push(args);
    const [operation, file] = args;
    if (operation === 'init') {
      assert.equal(cwd, project);
      assert.deepEqual(args, ['init', '--template', 'source-free', ordinary]);
      assert(!hosts.has(ordinary));
      await mkdir(ordinary); hosts.set(ordinary, 0); return {stdout: ''};
    }
    assert(hosts.has(cwd), 'All submissions must use the one initialized ordinary Host');
    if (operation === 'sql') {
      hosts.set(cwd, hosts.get(cwd)!+1);
      return {stdout: '{"total":3}\n'};
    }
    if (file === 'numeric-invalid.sql' || file === 'numeric-invalid-syntax.sql') {
      assert.equal(operation, 'check');
      return {stdout: JSON.stringify({outcome: 'completed', report: {verdict: 'invalid', runnable: {verdict: 'no'}}})};
    }
    if (operation === 'check' || operation === 'run') {
      const entry = nativeDefaultNumericQueries.find(value => file === `numeric-${value.name}.sql`);
      assert(entry); assert.equal(cwd, join(project, 'numeric-cases', 'ordinary'));
      assert.equal(await readFile(join(cwd, file), 'utf8'), entry.sql);
      if (operation === 'check') return {stdout: JSON.stringify({outcome: 'completed', report: {
        verdict: fault === 'check' ? 'undetermined' : 'verified', runnable: {verdict: fault === 'check' ? 'no' : 'yes'},
      }})};
      assert(!runs.has(entry.name), 'The original Program must be submitted only once');
      hosts.set(cwd, hosts.get(cwd)!+1);
      runs.set(entry.name, entry);
      return {stdout: JSON.stringify({version: 'actql-run-state/0.1', status: 'succeeded', run_id: entry.name})};
    }
    assert.equal(operation, 'result');
    const entry = runs.get(file); assert(entry);
    let cold = false;
    assert.equal(cwd, join(project, 'numeric-cases', 'ordinary'));
    try {await access(join(cwd, `numeric-${entry.name}.sql`));}
    catch (error) {assert.equal((error as CommandFailure).code, 'ENOENT'); cold = true;}
    if (cold) {
      saved.push(entry.name);
      if (entry.parameters) for (const name of ['numeric-declarations.json', 'numeric-parameters.json'])
        await assert.rejects(access(join(cwd, name)), {code: 'ENOENT'});
    }
    const rows = fault === 'live' || (cold && fault === 'saved') ||
      (fault === 'old-saved' && hosts.get(cwd) === nativeDefaultNumericQueries.length + 1) ? [{total: 4}] : entry.rows!;
    const returned = cold && entry.unordered ? rows.toReversed() : rows;
    return {stdout: returned.map(value => JSON.stringify(value)).join('\n')+'\n'};
  };
  return {project, cli: cli as ExpectedCli, calls, runs, saved, hosts};
}

test('default numeric oracle requires runnable checking and same Saved after original input removal', async t => {
  const fixture = await numericFixture(t);
  const observed = await observeNativeDefaultNumericQueries(fixture);
  const names = ['sum', 'average', 'decimal', 'controls', 'where', 'grouped',
    'empty', 'nulls', 'mixed-null', 'parameters', 'window-sum',
    'window-row-number', 'window-typed-null',
    'join-composition-3-window-after-join', 'join-composition-4-window-after-join',
    'join-composition-5-window-after-join', 'join-composition-6-window-after-join',
    'join-composition-7-window-after-join', 'join-composition-8-window-after-join',
    'join-composition-9-window-after-join', 'join-composition-10-window-after-join',
    'window-all-input-columns-1000-rows', 'date-literal', 'timestamp-literal',
    'generate-array-signed64', 'generate-array-unnest', 'farm-fingerprint-original', 'sha256-original',
    'to-json-string-original', 'json-value-original', 'json-value-prefix', 'regexp-contains-original',
    'array-length-original', 'unix-seconds-original', 'comma-join-original'];
  assert.equal(observed.length, names.length); assert.equal(fixture.runs.size, names.length);
  assert.equal(fixture.hosts.size, 1); assert.equal([...fixture.hosts.values()][0], names.length + 1);
  assert.deepEqual(nativeDefaultNumericQueries.map(entry => entry.name), names);
  assert.deepEqual(fixture.saved, [...names, ...names]);
  assert(observed.every(entry => entry.savedAfterLaterSubmissions));
  assert.deepEqual(observed[0].rows, [{total: 3}]);
  assert.deepEqual(observed[1].rows, [{total: 1.5}]);
  assert.deepEqual(observed[2].rows, [{total: '4.00'}]);
  const simpleWindowNames = ['window-sum', 'window-row-number', 'window-typed-null'];
  assert.deepEqual(observed.filter(({name}) => simpleWindowNames.includes(name)).map(({name, rows}) => ({name, rows})), [
    {name: 'window-sum', rows: [{id: 1, total: 3}, {id: 2, total: 8}]},
    {name: 'window-row-number', rows: [{id: 1, ordinal: 1}, {id: 2, ordinal: 2}]},
    {name: 'window-typed-null', rows: [{id: 1, total: null}, {id: 2, total: 3}, {id: 3, total: 8}]},
  ]);
  for (const entry of nativeDefaultNumericQueries.filter(({name}) => simpleWindowNames.includes(name))) {
    assert.match(entry.sql, / OVER \(ORDER BY id/u);
    assert.match(entry.sql, /ORDER BY id$/u);
  }
  for (const name of ['window-sum', 'window-typed-null']) {
    assert.match(nativeDefaultNumericQueries.find(entry => entry.name === name)!.sql,
      /SUM\(n\) OVER \(ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW\)/u);
  }
  assert.match(nativeDefaultNumericQueries.find(entry => entry.name === 'window-row-number')!.sql,
    /ROW_NUMBER\(\) OVER \(ORDER BY id\)/u);
  assert.match(nativeDefaultNumericQueries.find(entry => entry.name === 'window-typed-null')!.sql,
    /CAST\(NULL AS NUMBER\)/u);
  const fullWindow = observed.find(entry => entry.name === 'window-all-input-columns-1000-rows')!;
  assert.equal(fullWindow.rows?.length, 1000);
  assert.deepEqual(fullWindow.rows?.at(499), {id: 499, bucket: 4, score: 99, rn: 100, hits: 100});
  assert.deepEqual(fullWindow.rows?.at(500), {id: 500, bucket: 5, score: 0, rn: 1, hits: 1});
  assert.deepEqual(observed.find(entry => entry.name === 'date-literal')!.rows, [{x: '2026-01-02'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'timestamp-literal')!.rows,
    [{x: '2026-01-02T03:04:05.000Z'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'generate-array-signed64')!.rows,
    [{x: ['1', '2', '3']}]);
  assert.deepEqual(observed.find(entry => entry.name === 'generate-array-unnest')!.rows,
    [{x: '1'}, {x: '2'}, {x: '3'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'farm-fingerprint-original')!.rows,
    [{result: '-5528939962900187677'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'sha256-original')!.rows,
    [{x: 'ypeBEsobvcr6wjGzmiPcTaeG7/gUfE5yuYB3ha/uSLs=', missing: null,
      twice: 'v106/7c+/S7Gw2rTES3ZM+/tY8Thy//PqI4nWcFE8tg='}]);
  assert.deepEqual(observed.find(entry => entry.name === 'to-json-string-original')!.rows,
    [{result: '1'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'json-value-original')!.rows, [{result: null}]);
  assert.deepEqual(observed.find(entry => entry.name === 'regexp-contains-original')!.rows, [{result: true}]);
  assert.deepEqual(observed.find(entry => entry.name === 'json-value-prefix')!.rows, [{result: '9007199254740993'}]);
  assert.deepEqual(observed.find(entry => entry.name === 'array-length-original')!.rows,
    [{entries: '3', empty_count: '0', null_entry_count: '1', missing_count: null}]);
  assert.deepEqual(observed.find(entry => entry.name === 'unix-seconds-original')!.rows,
    [{before_epoch: '-1', present_seconds: '1230219000', missing_seconds: null}]);
  assert.deepEqual(observed.find(entry => entry.name === 'comma-join-original')!.rows, [
    {a_n: 1, b_n: 1}, {a_n: 1, b_n: 2}, {a_n: 1, b_n: 3},
    {a_n: 2, b_n: 1}, {a_n: 2, b_n: 2}, {a_n: 2, b_n: 3},
    {a_n: 3, b_n: 1}, {a_n: 3, b_n: 2}, {a_n: 3, b_n: 3},
  ]);
});

test('default numeric oracle refuses a successful check command with undetermined report before execution', async t => {
  const fixture = await numericFixture(t, 'check');
  await assert.rejects(observeNativeDefaultNumericQueries(fixture), /verified check required/u);
  assert.equal(fixture.calls.length, 2); assert.equal(fixture.runs.size, 0);
});

test('default numeric oracle refuses incorrect live rows without submitting a replacement Run', async t => {
  const fixture = await numericFixture(t, 'live');
  await assert.rejects(observeNativeDefaultNumericQueries(fixture), {code: 'ERR_ASSERTION'});
  assert.equal(fixture.runs.size, 1); assert.deepEqual(fixture.saved, []);
});

test('default numeric oracle refuses changed Saved rows without reprepare or reexecution', async t => {
  const fixture = await numericFixture(t, 'saved');
  await assert.rejects(observeNativeDefaultNumericQueries(fixture), {code: 'ERR_ASSERTION'});
  assert.equal(fixture.runs.size, 1); assert.deepEqual(fixture.saved, ['sum']);
});

test('same-project numeric oracle refuses an old Saved changed by later submissions', async t => {
  const fixture = await numericFixture(t, 'old-saved');
  await assert.rejects(observeNativeDefaultNumericQueries(fixture), {code: 'ERR_ASSERTION'});
  assert.equal(fixture.hosts.size, 1); assert.equal(fixture.runs.size, nativeDefaultNumericQueries.length);
  assert.equal(fixture.calls.filter(args => args[0] === 'init').length, 1);
});

async function fileFixture(t: TestContext, fault?: string) {
  const root = await mkdtemp(join(tmpdir(), 'native-file-numeric-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const project = join(root, 'numeric-file-source');
  const program = join(project, 'numeric-source.sql'), source = join(project, 'mock/data.json');
  const original = '{"items":[{"trend":"down"},{"trend":"up"}]}\n';
  const calls: CommandArgs[] = [];
  let reads = 0;
  const cli = async (args: CommandArgs, cwd: string) => {
    calls.push(args);
    if (args[0] === 'init') {
      assert.deepEqual(args, ['init', '--template', 'churn-risk-mock', project]);
      assert.equal(cwd, root);
      await mkdir(join(project, 'mock'), {recursive: true});
      await writeFile(source, original, {flag: 'wx'});
      return {stdout: ''};
    }
    assert.equal(cwd, project);
    if (args[0] === 'check') return {stdout: JSON.stringify({outcome: 'completed',
      report: {verdict: 'verified', runnable: {verdict: 'yes'}}})};
    if (args[0] === 'run') {
      assert.equal(calls.filter(value => value[0] === 'run').length, 1);
      if (fault === 'source') await writeFile(source, 'changed');
      return {stdout: JSON.stringify({status: 'succeeded', run_id: 'original-file-run'})};
    }
    assert.deepEqual(args, ['result', 'original-file-run', '--format', 'jsonl']);
    if (++reads === 1) {await access(program); await access(source);}
    else for (const path of [program, source]) await assert.rejects(access(path), {code: 'ENOENT'});
    const wrong = (fault === 'live' && reads === 1) || (fault === 'saved' && reads === 2);
    return {stdout: JSON.stringify({total: wrong ? 12 : 16, average: 8}) + '\n'};
  };
  return {root, cli: cli as ExpectedCli, calls, reads: () => reads};
}

test('File CASE oracle verifies complete 16/8 before input removal and same cold Saved', async t => {
  const fixture = await fileFixture(t);
  const observed = await observeNativeFileSourceNumeric(fixture);
  assert.equal(fixture.reads(), 2);
  assert.equal(observed.completeResultBeforeInputRemoval, true);
  assert.equal(observed.coldSavedWithoutProgramOrSource, true);
  assert.deepEqual(observed.rows, [{total: 16, average: 8}]);
});

for (const fault of ['live', 'saved', 'source']) test(`File CASE oracle refuses changed ${fault} without another Run`, async t => {
  const fixture = await fileFixture(t, fault);
  await assert.rejects(observeNativeFileSourceNumeric(fixture), {code: 'ERR_ASSERTION'});
  assert.equal(fixture.calls.filter(args => args[0] === 'run').length, 1);
  assert.equal(fixture.calls.filter(args => args[0] === 'init').length, 1);
});

// These are command/oracle ports, never a Native execution claim. The same
// fixture bytes also reach the real checker in native_file_task_boundary_js.
function fileBoundaryObservation(pid: number, closes = 1, events: readonly object[] = []) {
  return 'ACTQL_NATIVE_TIMINGS ' + JSON.stringify({pid, origin:'first_hook',elapsed_ns:1,clock_current:true,nested_inclusive:true,
    child_process_counters:false,phase_slots:39,counter_slots:70,initializing_drops:0,invalid_tags:0,invalid_amounts:0,clock_failures:0,overflow:false,stack_overflows:0,parallel_observed:false}) + '\n' +
    Array.from({length:39},(_,tag)=>'ACTQL_NATIVE_PHASE '+JSON.stringify({tag,name:['startup','config_auth','preparation','execution','save','close','saved_result','journal'][tag] ?? {32:'approval_material_complete',33:'approval_reviewer_sign',34:'approval_host_sign',35:'approval_resolution_commit',36:'approval_apply',37:'approval_publish',38:'approval_checkpoint_restore'}[tag] ?? 'private_phase',begins:tag === 5 ? closes : 0,ends:tag === 5 ? closes : 0,inclusive_ns:0,exclusive_ns:0,active:0,overlap:0,unmatched_end:0,sql_prepares:0,current_calls:0})+'\n').join('') +
    Array.from({length:70},(_,tag)=>'ACTQL_NATIVE_COUNTER '+JSON.stringify({tag,name:({0:'sqlite_open_calls',1:'sqlite_prepare_calls',2:'sqlite_step_calls',3:'sqlite_exec_calls',16:'member_hash_calls',17:'parse_check_calls',18:'current_calls',19:'account_auth_calls',20:'run_record_save_calls',22:'host_authorize_calls',23:'captured_read_authorize_calls',24:'publisher_authorize_calls',25:'run_record_read_calls',26:'adoption_digest_calls',46:'backing_allocated_bytes',47:'backing_explicit_zeroed_bytes',64:'signing_full_boundary_calls',65:'signing_helper_revalidation_calls',66:'request_query_parse_calls',67:'request_query_lower_calls',68:'request_semantic_check_calls',69:'request_program_compile_calls'})[tag] ?? 'private_counter',count:0})+'\n').join('') +
    'ACTQL_NATIVE_ACCEPTANCE_BEGIN ' + JSON.stringify({pid, count: events.length, limit: 32, complete: true}) + '\n' +
    events.map((event, seq) => 'ACTQL_NATIVE_ACCEPTANCE_EVENT ' + JSON.stringify({pid, seq, ...event}) + '\n').join('') +
    'ACTQL_NATIVE_ACCEPTANCE_END ' + JSON.stringify({pid, count: events.length}) + '\n';
}

async function fileBoundaryFixture(t: TestContext, fault?: string) {
  const root = await mkdtemp(join(tmpdir(), 'native-file-task-boundary-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const project = join(root, 'file-task-boundary'), source = join(project, 'mock/data.json');
  const program = join(project, 'file-task-boundary.json');
  const wire = await readFile(new URL('./fixtures/native-file-task-boundary.json', import.meta.url));
  const original = projectTemplateFiles('churn-risk-mock')['mock/data.json'];
  const calls: CommandArgs[] = [], environment: NodeJS.ProcessEnv = {ACTQL_NATIVE_TIMINGS: 'prior'};
  let reads = 0, pid = 1700;
  const cli = async (args: CommandArgs, cwd: string) => {
    calls.push(args);
    if (args[0] === 'init') {
      assert.deepEqual(args, ['init', '--template', 'churn-risk-mock', project]); assert.equal(cwd, root);
      await mkdir(join(project, 'mock'), {recursive: true}); await writeFile(source, original, {flag: 'wx'});
      return {stdout: ''};
    }
    assert.equal(cwd, project);
    if (args[0] === 'check' || args[0] === 'run') {
      assert.deepEqual(await readFile(program), wire);
      assert.deepEqual(args, [args[0], 'file-task-boundary.json', '--format', 'json', '--json']);
      if (args[0] === 'check') return {stdout: JSON.stringify({outcome: 'completed', report: {
        verdict: fault === 'check' ? 'undetermined' : 'verified', runnable: {verdict: 'yes'}}})};
      assert.equal(calls.filter(value => value[0] === 'run').length, 1);
      if (fault === 'source') await writeFile(source, 'changed');
    } else {
      assert.deepEqual(args, ['result', 'original-file-boundary', '--result', 'answer', '--format', 'jsonl']);
      if (++reads === 1) {await access(program); await access(source);}
      else for (const path of [program, source]) await assert.rejects(access(path), {code: 'ENOENT'});
    }
    assert.equal(environment.ACTQL_NATIVE_TIMINGS, '1');
    assert.equal(environment.ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS, '1');
    const wrong = (fault === 'live' && reads === 1) || (fault === 'saved' && reads === 2);
    const stdout = args[0] === 'run' ? JSON.stringify({version: 'actql-run-state/0.1',
      status: 'succeeded', run_id: 'original-file-boundary'}) : JSON.stringify({id: wrong ? 1 : 2}) + '\n';
    const native = fileBoundaryObservation(fault === 'same-process' ? 1701 : ++pid,
      fault === 'close-missing' ? 0 : fault === 'close-retry' ? 2 : 1);
    return {code: 0, signal: null, stdout, stderr: fault === 'observations' ? '' : native +
      'ACTQL_NATIVE_LAUNCHER_TIMINGS {"units":"nanoseconds","preparation":0,"child":1,"total":1}\n'};
  };
  return {root, cli: cli as ExpectedCli, environment, calls, reads: () => reads};
}

test('File task boundary oracle retains exact Program, two complete rows counted and original cold Saved', async t => {
  const fixture = await fileBoundaryFixture(t);
  const observed = await observeNativeFileTaskBoundary(fixture);
  assert.equal(fixture.reads(), 2); assert.deepEqual(observed.rows, [{id: 2}]);
  assert.deepEqual(observed.independentCheckedFixture, {tasks: 33, units: 30, acquisitions: 1, capturedPrefix: 1});
  assert.equal(observed.firstCommandCleanupObserved, true); assert.equal(observed.independentPhysicalAck, false);
  assert.equal(observed.coldSavedWithoutProgramOrSource, true);
  assert.equal(fixture.calls.filter(args => args[0] === 'run').length, 1);
  assert.deepEqual(fixture.environment, {ACTQL_NATIVE_TIMINGS: 'prior'});
});

for (const fault of ['check', 'live', 'saved', 'source', 'close-missing', 'close-retry', 'observations', 'same-process'])
  test(`File task boundary oracle refuses ${fault} without another Run or replaced original`, async t => {
    const fixture = await fileBoundaryFixture(t, fault);
    await assert.rejects(observeNativeFileTaskBoundary(fixture), {code: 'ERR_ASSERTION'});
    assert.equal(fixture.calls.filter(args => args[0] === 'run').length, fault === 'check' ? 0 : 1);
    assert.equal(fixture.calls.filter(args => args[0] === 'init').length, 1);
    assert.deepEqual(fixture.environment, {ACTQL_NATIVE_TIMINGS: 'prior'});
  });

const fixtureCid = (value: string) => 'sha256:' + createHash('sha256').update(value).digest('hex');

// Independent WITH-set golden: values/derive/select per literal branch,
// N-1 appends and the final group/select. Port fields follow the common emitter;
// no padding supplies size. This is not actual Native layout/size evidence.
function unionPlanFixture(branches: number) {
  const compiled = fixtureCid(`compiled-${branches}`), steps: LogicalStep[] = [];
  const append = (operator: string, producers: readonly LogicalOutput[] = []) => {
    const index = steps.length, step = fixtureCid(`step-${branches}-${index}`);
    const output = fixtureCid(`output-${branches}-${index}`);
    steps.push({step_id: step, key: {version: 'actql-logical-step-key/0.1',
      compiled_plan_cid: compiled, self_cid: step, stage_ordinal: 0,
      occurrence: {kind: 'operation', operation_ordinal: index}}, operator,
      names: operator === 'derive' || operator === 'group' ? [] : [`binding-${index}`],
      can_stop_before: false, can_stop_after: false, stop_reason: 'not_installed',
      ports: [...producers.map((producer, ordinal) => ({
        port_id: fixtureCid(`input-${branches}-${index}-${ordinal}`), role: 'input',
        port_ordinal: ordinal, carrier: 'relation', carrier_contract_cid: fixtureCid('relation'),
        can_sample: false, sample_reason: 'not_installed', source: {kind: 'logical_output', step_id: producer.step, output_port_id: producer.output},
      })), {port_id: output, role: 'output', port_ordinal: 0, carrier: 'relation',
        carrier_contract_cid: fixtureCid('relation'), can_sample: false, sample_reason: 'not_installed',
        source: {kind: 'logical_output', step_id: step, output_port_id: output}}]});
    return {step, output};
  };
  const terms = Array.from({length: branches}, () => append('select', [append('derive', [append('values')])]));
  let combined = terms[0];
  for (const term of terms.slice(1)) combined = append('append', [combined, term]);
  append('select', [append('group', [combined])]);
  return {version: 'actql-plan-view/0.1', compiled_plan_cid: compiled,
    observation: 'static', provider_io: 0, quantities: [{kind: 'unknown', unit: 'work', reason: 'not_observed'}],
    capabilities: {static_plan: true, inspect: false, durable_control: false, sample_capture: [],
      full_intermediate_retention: [], cost_guard: false, execution_batch: false, policy_revision_cid: fixtureCid('policy')},
    logical_map: {version: 'actql-logical-map/0.1', compiled_plan_cid: compiled,
      program_definition_cid: fixtureCid(`program-${branches}`), self_cid: fixtureCid(`map-${branches}`), steps}};
}

async function unionFixture(t: TestContext, fault?: string) {
  const root = await mkdtemp(join(tmpdir(), 'native-union-metadata-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const project = join(root, 'ordinary-union-metadata');
  const calls: {args: CommandArgs; cwd: string; expectedCode: number}[] = [];
  const runs = new Map<string, UnionCase>(), explains = new Map<string, number>();
  const cli = async (args: CommandArgs, cwd: string, expectedCode = 0) => {
    calls.push({args, cwd, expectedCode});
    const reply = (value: unknown) => ({stdout: typeof value === 'string' ? value : JSON.stringify(value), elapsedMs: 17});
    const [operation, id] = args;
    if (operation === 'init') {
      assert.equal(cwd, root);
      assert.deepEqual(args, ['init', '--template', 'source-free', project]);
      await mkdir(project, {mode: 0o700});
      await writeFile(join(project, 'actql.config.json'), JSON.stringify(fault === 'profile' ? {profile: 'enlarged'} : {}));
      return reply('');
    }
    assert.equal(cwd, project, 'Reuse one ordinary installation');
    if (operation === 'run') {
      const entry = nativeDefaultUnionCases.find(value => id === `union-${value.branches}.sql`);
      assert(entry); assert(!runs.has(id), 'Never resubmit an original');
      const sql = await readFile(join(project, id), 'utf8');
      assert.equal(sql.match(/SELECT [0-9]+ AS v/gu)!.length, entry.branches);
      assert.equal(sql.match(/UNION ALL/gu)!.length, entry.branches - 1);
      runs.set(id, entry);
      return reply({version: 'actql-run-state/0.1', status: fault === 'run' ? 'failed' : 'succeeded', run_id: id});
    }
    if (operation === 'sql') {
      if (id === 'SELECT )') {assert.equal(expectedCode, 1); return reply('syntax refused');}
      assert.equal(id, 'SELECT 9821 AS n');
      return reply(fault === 'recovery' ? '{"n":0}\n' : '{"n":9821}\n');
    }
    const runId = operation === 'explain' || operation === 'status' ? args[2] : id;
    const entry = runs.get(runId); assert(entry);
    await assert.rejects(access(join(project, runId)), {code: 'ENOENT'});
    const ref = {namespaceId: 'workspace:original', authorityScopeCid: fixtureCid('original-scope'),
      runDefinitionCid: fixtureCid(runId)};
    if (operation === 'status') {
      assert.deepEqual(args, ['status', '--run-id', runId, '--json']);
      return reply({kind: 'local_saved_run_state', ref, state: {version: 'actql-run-state/0.1',
        status: 'succeeded', run_id: fault === 'status-run' ? 'foreign-run' : runId}});
    }
    if (operation === 'result') {
      const wrong = fault === 'saved' || (fault === 'old-saved' && runs.size === 3 && runId === 'union-11.sql');
      return reply(JSON.stringify({total: wrong ? -1 : entry.total}) + '\n');
    }
    assert.equal(operation, 'explain'); assert.equal(args[3], '--json');
    const count = explains.get(runId) ?? 0; explains.set(runId, count + 1);
    const plan = unionPlanFixture(entry.branches);
    if (fault === 'explain' && count > 0) plan.logical_map.steps[0].names = ['changed'];
    if (fault === 'truncated-plan') plan.logical_map.steps.pop();
    if (fault === 'missing-branch') plan.logical_map.steps.splice(0, 3);
    if (fault === 'missing-derive') {
      const [removed] = plan.logical_map.steps.splice(1, 1), seed = plan.logical_map.steps[0];
      for (const [ordinal, step] of plan.logical_map.steps.entries()) {
        step.key.occurrence.operation_ordinal = ordinal;
        for (const port of step.ports) if (port.role === 'input' && port.source.step_id === removed.step_id)
          port.source = {kind: 'logical_output', step_id: seed.step_id, output_port_id: seed.ports[0].port_id};
      }
    }
    if (fault === 'truncated-ports') plan.logical_map.steps.at(-1)!.ports.pop();
    if (fault === 'dangling-producer') plan.logical_map.steps.at(-1)!.ports[0].source = {kind: 'logical_output'};
    if (fault === 'plan-binding') plan.logical_map.compiled_plan_cid = fixtureCid('foreign-plan');
    const envelope = {version: 'actql-run-plan-view/0.1', run_ref: fault === 'foreign-run' ?
      {...ref, runDefinitionCid: fixtureCid('foreign-run')} : ref,
      plan_view: fault === 'empty-plan' ? {} : plan};
    return reply(fault === 'truncated-json' ? JSON.stringify(envelope).slice(0, -1) : envelope);
  };
  return {root, cli: cli as ExpectedCli, calls, runs, explains};
}

test('UNION metadata oracle requires ordinary 11/17/24, cold Saved and identical repeated explain', async t => {
  const fixture = await unionFixture(t);
  const result = await observeNativeDefaultUnionMetadata(fixture);
  assert.deepEqual(result.cases.map(value => value.branches), [11, 17, 24]);
  assert.deepEqual(result.cases.map(value => value.total), [55, 136, 276]);
  assert.equal(fixture.runs.size, 3);
  assert.equal(fixture.calls.filter(value => value.args[0] === 'init').length, 1);
  assert.equal(fixture.calls.filter(value => value.args[0] === 'result').length, 6);
  assert.deepEqual([...fixture.explains.values()], [2, 2, 2]);
  assert(result.cases.every(value => value.runElapsedMs === 17 && value.recoveryAfterInvalidQuery));
  assert(result.cases.at(-1)!.planBytes > 65536);
  assert(result.cases.every(value => value.planBytes > 0 && value.logicalSteps === 4 * value.branches + 1));
  assert(result.cases.every(value => value.storedRunMetadataBytes === null));
  assert.equal(fixture.calls.filter(value => value.args[0] === 'status').length, 3);
});

for (const fault of ['profile', 'run', 'recovery', 'saved', 'explain', 'old-saved']) {
  test(`UNION metadata oracle retains ${fault} failure without resubmission`, async t => {
    const fixture = await unionFixture(t, fault);
    await assert.rejects(observeNativeDefaultUnionMetadata(fixture), {code: 'ERR_ASSERTION'});
    assert.equal(fixture.calls.filter(value => value.args[0] === 'init').length, 1);
    assert.equal(fixture.calls.filter(value => value.args[0] === 'run').length, fixture.runs.size);
    assert(fixture.runs.size <= 3);
  });
}

for (const fault of ['empty-plan', 'foreign-run', 'status-run', 'truncated-plan', 'missing-branch', 'missing-derive',
  'truncated-ports', 'dangling-producer', 'plan-binding', 'truncated-json']) {
  test(`UNION metadata oracle rejects ${fault} at the first original without replacement`, async t => {
    const fixture = await unionFixture(t, fault);
    await assert.rejects(observeNativeDefaultUnionMetadata(fixture), error =>
      ((error as CommandFailure).code === 'ERR_ASSERTION' &&
        (fault !== 'missing-derive' || /Retain every literal evaluation/u.test((error as CommandFailure).message))) ||
      (fault === 'truncated-json' && error instanceof SyntaxError));
    assert.equal(fixture.runs.size, 1);
    assert.equal(fixture.calls.filter(value => value.args[0] === 'init').length, 1);
    assert.equal(fixture.calls.filter(value => value.args[0] === 'run').length, 1);
    assert.equal(fixture.calls.filter(value => value.args[0] === 'explain').length,
      fault === 'status-run' ? 0 : 1);
  });
}
