import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {nativeJoinedFileInput} from '../../../../scripts/fixtures/native-joined-model-run.mjs';
import {nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import localSqliteFormat from '../../../../scripts/local-sqlite-format.json' with {type: 'json'};
import {inspectNamedResultManifest, residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {adopt, binary, collection, path, runtime} from './adopted-snowflake-a9-source.fixture.mjs';
import {decimal38} from './snowflake-response.fixture.mjs';

const invoke = promisify(execFile);
const projection = 'SELECT "ACCOUNT_ID","ACTIVE_USERS","TREND" FROM "PRODUCT"."USAGE"."USAGE_30D"';
const predicate = /^WHERE\s+(?:"ACCOUNT_ID"\s*=\s*'a1'|\(\s*"ACCOUNT_ID"\s*=\s*'a1'\s*\))$/u;
const dataFile = 'accounts.json';
const files = nativeJoinedFileInput();

async function prepareOperator(directory: string) {
  const read = async (name: string) => JSON.parse(await readFile(join(directory, name), 'utf8'));
  const configuration = await read('config.json');
  const account = await read('account.json');
  const sourceFile = 'source-installation.json';
  const data = join(dirname(directory), dataFile);
  const payload = structuredClone(files.payload);
  const [file] = Object.values(payload);
  file.accounts.rows = [
    {id: 'a2', notes: 'excluded by the predicate'}, {id: 'a1', notes: 'local account'},
    {id: 'a4', notes: 'no matching usage'},
  ];
  const source = {kind: 'declared_file', connections: canonicalJson(files.connections),
    catalog: canonicalJson(files.catalog), data_file: data};
  configuration.native.local.source_file = sourceFile;
  configuration.native.local.installation_files.push(sourceFile);
  configuration.native.local.installation_files.sort();
  account.entries.push({...residentSourceFixturePermission('accounts-read', 'accounts', 'read'),
    connection: {any_of: [files.connection]}});
  account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
  await Promise.all([
    writeFile(join(directory, 'config.json'), canonicalJson(configuration)),
    writeFile(join(directory, 'account.json'), canonicalJson(account)),
    writeFile(join(directory, sourceFile), canonicalJson({version: 'actql-config/0.1', native: {source}}), {flag: 'wx'}),
    writeFile(data, canonicalJson(payload), {flag: 'wx'}),
  ]);
}

type Report = 'pushdown' | 'residual' | 'staged' | 'direct';

function program(report: Report) {
  const leading = report === 'pushdown';
  const scan = leading || report === 'residual' ? [{filter: {literal: true}}] : [];
  const filter = {filter: {eq: [{field: 'ACCOUNT_ID'}, {literal: 'a1'}]}};
  const fields = ['ACCOUNT_ID', 'ACTIVE_USERS', 'TREND'];
  const file = {id: 'file', inputs: {account: files.source.inputs.account},
    steps: [...scan, {select: ['id', 'notes'], as: 'rows'}],
    results: {rows: {from: 'rows', fields: ['id', 'notes']}}};
  // Only the leading predicate belongs to the Snowflake read. The control
  // filters the materialized rows before the same local JOIN and sort.
  return {version: 'actql/0.1', id: 'usage-by-account', stages: [
    {id: 'usage', inputs: {remote: {connector: 'snowflake', resource: 'usage_30d', view: 'records'}},
      steps: [...(leading ? [filter] : scan), {select: fields, as: 'captured'}],
      results: {rows: {from: 'captured', fields}}},
    ...(report === 'direct' ? [] : [file]),
    {id: 'report', inputs: {usage: {result: {stage: 'usage', result: 'rows'}},
      account: report === 'direct' ? files.source.inputs.account : {result: {stage: 'file', result: 'rows'}}},
      steps: [...(leading ? [] : [{from: 'usage', ...filter, as: 'eligible'}]),
        {from: leading ? 'usage' : 'eligible', join: {with: 'account', kind: 'inner', max_output_rows: 10,
          on: [{left: 'ACCOUNT_ID', right: 'id'}], select: {id: 'left.ACCOUNT_ID',
            active_users: 'left.ACTIVE_USERS', trend: 'left.TREND', notes: 'right.notes'}}},
        {sort: [{field: 'trend', dir: 'asc', nulls: 'first'}], as: 'ordered'}],
      results: {rows: {from: 'ordered', fields: ['id', 'active_users', 'trend', 'notes']}}}],
    results: {records: {from: {stage: 'report', result: 'rows'}}}};
}

async function runReport(t: TestContext, report: Report) {
  const fixture = await adopt(t, 'empty-partition', {
    prepareOperator, filtered: report === 'pushdown',
    inputRows: [['a1', decimal38, 'down'], ['a2', '0', 'flat'], ['a1', '1', null]],
  });
  const directory = join(fixture.directory, 'source');
  const env = {...process.env, ...Object.fromEntries(fixture.environment.map(({name, value}) => [name, value])),
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
  const cli = async (...args: string[]) => {
    const child = invoke(binary, ['--mode', 'local', '--config-root', directory, '--config-file', 'config.json',
      ...args], {cwd: fixture.scratch.path, env, timeout: 30_000});
    const pid = child.child.pid;
    assert(pid);
    return {stdout: (await child).stdout, pid};
  };
  const save = (name: string, text: string) => writeFile(join(directory, name), text, {flag: 'wx', mode: 0o600});
  await save('report.json', JSON.stringify(program(report)));
  const input = ['--format', 'aql-json', '--program-file', 'report.json'];
  const checked = JSON.parse((await cli('check', ...input, '--json')).stdout);
  assert.equal(checked.outcome, 'completed');
  assert.equal(checked.report.scope.kind, 'bound_input');
  assert.equal(checked.report.verdict, 'verified');
  assert.deepEqual(fixture.requests(), []);
  if (report === 'direct' || report === 'staged') {
    t.diagnostic(JSON.stringify({report, outcome: checked.outcome, scope: checked.report.scope.kind,
      verdict: checked.report.verdict, runnable: checked.report.runnable, checkRequests: fixture.requests().length}));
  }
  if (report === 'direct' && checked.report.runnable.verdict === 'no') {
    assert.deepEqual(checked.report.runnable.reasons, [{code: 'implementation_limit'}]);
    fixture.scratch.passed();
    return;
  }
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  const {plan, context} = JSON.parse((await cli('explain', ...input, '--explanation-json')).stdout);
  assert.equal(plan.provider_io, 0);
  assert.equal(plan.capabilities.static_plan, true);
  const operators = plan.logical_map.steps.map((step: {operator: string}) => step.operator);
  assert(operators.includes('filter') && operators.indexOf('join') >= 0 &&
    operators.indexOf('sort') > operators.indexOf('join'));
  type Source = {kind: string; link_state: string; source_view: {connector: string; resource: string}};
  const sources = context.items.filter((item: Source) => item.kind === 'source');
  const reads = sources.map(({link_state, source_view}: Source) =>
    [link_state, source_view.connector, source_view.resource]);
  assert.deepEqual(reads.sort(), [['linked', files.connection, 'accounts'], ['linked', 'snowflake', 'usage_30d']]);
  assert.deepEqual(plan.quantities.find((q: {unit: string}) => q.unit === 'work'),
    {kind: 'unknown', reason: 'not_observed', unit: 'work'});
  assert.deepEqual(fixture.requests(), []);
  const original = await cli('new-submission', '--request-id', 'usage-by-account');
  await save('submission.json', original.stdout);
  const submission = ['--submission-ref-file', 'submission.json'];
  const run = await cli('run', ...input, '--json', ...submission, '--operation-attempt-id', 'usage-report');
  const state = JSON.parse(run.stdout);
  assert.equal(state.status, 'succeeded');
  const sends = fixture.requests();
  assert.equal(sends.length, 3);
  assert.deepEqual(sends[0].slice(0, 2), ['POST', collection]);
  assert.deepEqual(sends.slice(1), [['GET', path, {}], ['GET', path, {partition: '1'}]]);
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journal = join(fixture.directory, stateDirectory, journalDatabaseFile);
  const hold = (name: string) => rename(name, name + '.withheld');
  await hold(join(directory, 'report.json'));
  await hold(join(fixture.directory, dataFile));
  const lookup = await cli('lookup-submission', ...submission);
  assert.notEqual(lookup.pid, run.pid);
  const {ref} = JSON.parse(lookup.stdout);
  assert.match(ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
  const retained = JSON.parse((await cli('explain', '--run', state.run_id, '--json')).stdout);
  assert.deepEqual(retained.run_ref, ref);
  await save('ref.json', JSON.stringify(ref));
  const manifest = inspectNamedResultManifest(journal, ref.runDefinitionCid);
  const cid = manifest.results.records.logical_result_cid;
  assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
  const read = await cli('read', ...submission, '--ref-file', 'ref.json', '--result-name', 'records',
    '--purpose', 'inspection', '--format', 'jsonl', '--attempt-id', 'read-usage', '--max-output-bytes', '65536');
  assert.notEqual(read.pid, run.pid);
  const rows = read.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(rows, [
    {id: 'a1', active_users: '1', trend: null, notes: 'local account'},
    {id: 'a1', active_users: decimal38, trend: 'down', notes: 'local account'},
  ]);
  const afterRead = fixture.requests();
  assert.deepEqual(afterRead, sends);
  assert.deepEqual(inspectNamedResultManifest(journal, ref.runDefinitionCid), manifest);
  const submitted = fixture.submittedStatement;
  assert(submitted);
  t.diagnostic(JSON.stringify({report, planIO: plan.provider_io, runPid: run.pid, lookupPid: lookup.pid,
    readPid: read.pid, orderedRows: rows.length, logicalResultCid: cid,
    coldAdditionalRequests: afterRead.length - sends.length, submitted}));
  fixture.scratch.passed();
  return {submitted, rows, cid};
}

test('Snowflake filters before a local File JOIN and a cold reader gets the same ordered Result', async t => {
  const local = await runReport(t, 'residual');
  assert(local);
  assert.equal(local.submitted, projection);
  const pushed = await runReport(t, 'pushdown');
  assert(pushed);
  assert.deepEqual(pushed.rows, local.rows);
  assert.equal(pushed.cid, local.cid);
  assert.match(pushed.submitted.slice(projection.length).trim(), predicate,
    'The Snowflake request itself must carry the checked predicate');
});

test('a runnable Snowflake Result JOIN with a direct File must plan and return the staged rows', async t => {
  const staged = await runReport(t, 'staged');
  assert(staged);
  assert.equal(staged.submitted, projection);
  const direct = await runReport(t, 'direct');
  if (direct) {
    assert.deepEqual(direct.rows, staged.rows);
    assert.equal(direct.cid, staged.cid);
  }
});
