// Run only in the same normal installed namespace as required README consumers.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {join, isAbsolute} from 'node:path';
import {setTimeout} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {open} from '@actql/node';
import type {Client, Execution, RunReference} from '../../packages/sdk/index.mjs';

type Failure = Readonly<{name?: string; code?: string; message: string}>;
type ObservedFailure = {name?: string; code?: string; message?: string; rowsYielded?: number};
type Span = <T>(step: string, operation: () => Promise<T>) => Promise<T>;
type HostCase = {
  id: string; complete: boolean; hostOpenCalls?: number; firstClose?: string;
  firstCloseCalls?: number; cleanup?: Failure[]; step?: string; firstFailedStep?: string;
  primary?: Failure; beforeCloseRecorded?: boolean;
  scopedOpenPaths?: {before: readonly string[]; after: readonly string[]};
  aliveScopedFD?: {before: number; after: number}; ref?: RunReference; resultName?: string;
  rows?: unknown; accountId?: string; originalAccountRetained?: boolean; rawBytes?: number;
  canonicalAccountUnchanged?: boolean;
  sameLiveHost?: boolean; currentControls?: unknown;
};
type Account = {account_id: string};
import {observeRecordApprovalDescriptors} from './record-approval/scoped-fds.fixture.mjs';

const [prefix] = process.argv.slice(2);
assert.equal(typeof prefix, 'string'); assert(isAbsolute(prefix!));
const report: {case: string; pid: number; cases: HostCase[]; cleanup: Failure[]; complete: boolean; primary?: Failure} = {case: 'packed-account-construction', pid: process.pid,
  cases: [], cleanup: [], complete: false};
const failures: unknown[] = [];
const facts = (error: unknown): Failure => ({name: (error as ObservedFailure | undefined)?.name,
  code: (error as ObservedFailure | undefined)?.code,
  message: String((error as ObservedFailure | undefined)?.message ?? '').slice(0, 2048)});
const save = (path: string, body: unknown) => writeFile(path, JSON.stringify(body, null, 2) + '\n', {mode: 0o600});
const progress = () => save(prefix + '.progress.json', report);
const directory = process.cwd(), defaultState = join(directory, 'default-state');
const sourceAccountPath = (stateDir: string) => join(stateDir, 'source', 'account.json');
const runtime = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')));

async function adoptAccount(stateDir: string, account?: object) {
  const adopter = process.env.ACTQL_TEST_ACCOUNT_ADOPTER;
  assert(adopter && isAbsolute(adopter));
  const {stdout} = await promisify(execFile)(
    process.execPath, [adopter, stateDir, runtime, JSON.stringify(account ?? null)],
    {timeout: 30_000},
  );
  return JSON.parse(stdout) as Account;
}

async function observeOriginal(stateDir: string, row: HostCase) {
  const original = await readFile(sourceAccountPath(stateDir));
  assert.deepEqual(await readFile(join(stateDir, 'state', 'account.json')), original);
  row.originalAccountRetained = true;
  row.accountId = (JSON.parse(original.toString()) as Account).account_id;
  return original.toString();
}

async function withHost(id: string, stateDir: string,
  action: (client: Client, row: HostCase, span: Span, adopted?: Account) => Promise<void>,
  adopt?: () => Promise<Account>) {
  const row: HostCase & {hostOpenCalls: number; firstCloseCalls: number} = {id, hostOpenCalls: 0, firstClose: 'not-attempted', firstCloseCalls: 0,
    cleanup: [], complete: false};
  report.cases.push(row);
  let client: Client | undefined, primary: unknown;
  const cleanup: unknown[] = [];
  const span: Span = async (step, operation) => {
    row.step = step; await progress();
    try {return await operation();}
    catch (error) {row.firstFailedStep ??= step; throw error;}
  };
  try {
    const adopted = adopt === undefined ? undefined : await span('adopt-account', adopt);
    row.hostOpenCalls++;
    client = await span('open', () => open({stateDir, durability: 'durable'}));
    await action(client, row, span, adopted);
  } catch (error) {primary = error; row.primary = facts(error);}
  finally {
    row.firstClose = client === undefined ? 'not-attempted' : 'pending';
    // Persist the original failure/Run/current-control facts BEFORE first close.
    try {
      row.beforeCloseRecorded = true;
      await save(`${prefix}-${id}.pending.json`, {pid: report.pid, ...row});
    } catch (error) {row.beforeCloseRecorded = false; cleanup.push(error);}
    if (client !== undefined) try {
      row.step = 'FIRST-close';
      try {await progress();} catch (error) {cleanup.push(error);}
      row.firstCloseCalls++;
      await client.close(); row.firstClose = 'returned';
    } catch (error) {row.firstClose = 'threw'; cleanup.push(error);}
    if (row.firstClose === 'returned') try {
      // The process cwd is a directory reference in lsof, not a retained Host
      // descriptor. Observe the actual state and explicit Account originals.
      const roots = [stateDir];
      const before = await observeRecordApprovalDescriptors(roots);
      await setTimeout(100);
      const after = await observeRecordApprovalDescriptors(roots);
      row.scopedOpenPaths = {before: before.openPaths, after: after.openPaths};
      row.aliveScopedFD = {before: before.openPaths.length, after: after.openPaths.length};
      assert.deepEqual(row.aliveScopedFD, {before: 0, after: 0});
    } catch (error) {cleanup.push(error);}
    row.cleanup = cleanup.map(facts);
    row.complete = primary === undefined && cleanup.length === 0 && row.firstClose === 'returned';
    try {await save(`${prefix}-${id}.observation.json`, {pid: report.pid, ...row});}
    catch (error) {cleanup.push(error); row.complete = false;}
    if (primary !== undefined) failures.push(primary);
    failures.push(...cleanup);
  }
  return row;
}
async function smallResult(client: Client, row: HostCase, span: Span) {
  const run = await span('submit-small', () => client.startSource('SELECT 7 AS n', {format: 'sql'}));
  row.ref = run.ref; await progress();
  const terminal = await span('wait-small', () => run.wait());
  assert.equal(terminal.status, 'succeeded'); assert.equal(terminal.result_available, true);
  const names = (terminal.next_action as {results?: string[]} | undefined)?.results;
  assert(Array.isArray(names) && names.length === 1);
  row.resultName = names[0];
  const result = run.result(names[0]!);
  row.rows = await span('read-small', () => result.all());
  assert.deepEqual(row.rows, [{n: 7}]);
  return result;
}
async function refusedRead(result: ReturnType<Execution['result']>) {
  let original: ObservedFailure | undefined;
  try {await result.all();} catch (error) {original = error as ObservedFailure;}
  assert(original, 'Current Account restriction must refuse the actual public Result read');
  assert.equal(original.code, 'ResultAccessDenied');
  assert.equal(original.rowsYielded, 0);
  return {code: original.code, rowsYielded: original.rowsYielded};
}

await withHost('bootstrap', defaultState, async (client, row, span) => {
  // Default Account adoption is lazy and belongs to the first real Request.
  await smallResult(client, row, span);
  await span('read-adopted-account', () => observeOriginal(defaultState, row));
});

// Select the large spelling before adoption. Existing installations retain
// their exact original Account and must refuse in-place replacement.
const paddedDirectory = join(directory, 'padded');
await withHost('padded-adopted', paddedDirectory, async (client, row, span, originalPadded) => {
  const actual = await span('read-padded-account', () => observeOriginal(paddedDirectory, row));
  row.rawBytes = Buffer.byteLength(actual); assert(row.rawBytes > 1048576);
  assert.deepEqual(JSON.parse(actual), originalPadded);
  row.canonicalAccountUnchanged = true;
  await smallResult(client, row, span);
}, () => adoptAccount(paddedDirectory));

const explicitDirectory = join(directory, 'explicit');
const explicitAccount = sourceAccountPath(explicitDirectory);
const authored = {version: 'actql-execution-account-config/0.1', account_id: 'packed-account-operator',
  entries: [{entry_id: 'actual-current-read', outcome: 'allow', principal: {all: true},
    connection: {all: true}, resource: {all: true}, operation: {all: true}, exclusions: []}]};
await withHost('installed-explicit', explicitDirectory, async (client, row, span) => {
  const original = await span('read-explicit-account', () => observeOriginal(explicitDirectory, row));
  assert.deepEqual(JSON.parse(original), authored);
  row.rawBytes = Buffer.byteLength(original); assert(row.rawBytes > 1048576);
  const result = await smallResult(client, row, span);
  // All controls use this SAME live Host and its original Result. No reopen,
  // copied permit or replacement submission can conceal stale currency.
  row.sameLiveHost = true;
  const restricted = structuredClone(authored); restricted.entries[0]!.outcome = 'deny';
  const changed = {...authored, account_id: 'different-packed-account'};
  const padding = ' '.repeat(original.length - original.trimStart().length);
  let sameAccountRestriction, changedAccount;
  try {
    await span('restrict-same-account', () => writeFile(explicitAccount, padding + JSON.stringify(restricted)));
    sameAccountRestriction = {...await span('read-same-account-denied', () => refusedRead(result)),
      sameAccountId: restricted.account_id === authored.account_id};
    await span('change-account-id', () => writeFile(explicitAccount, padding + JSON.stringify(changed)));
    changedAccount = {...await span('read-changed-account-denied', () => refusedRead(result)),
      differentAccountId: changed.account_id !== authored.account_id};
  } finally {
    await span('restore-original-account', () => writeFile(explicitAccount, original));
  }
  const restoredRows = await span('read-restored-same-host', () => result.all());
  assert.deepEqual(restoredRows, [{n: 7}]);
  row.currentControls = {sameAccountRestriction, changedAccount, restoredRows};
}, () => adoptAccount(explicitDirectory, authored));
report.complete = failures.length === 0 && report.cases.every(row => row.complete);
if (failures.length) report.primary = facts(failures[0]);
await save(prefix + '.observation.json', report);
if (failures.length) throw new AggregateError(failures, 'PackedAccountConstructionFailed', {cause: failures[0]});
assert(report.complete);
console.log(JSON.stringify(report));
