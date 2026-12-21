// Required Account consumers of the existing verified normal package set.
// No package producer, checkout runtime import or new CI job.
import assert from 'node:assert/strict';
import {mkdir, copyFile, writeFile, readFile, symlink, readlink, unlink} from 'node:fs/promises';
import {join, dirname, isAbsolute} from 'node:path';
import {verifyNodeBenchmarkPackages, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';

export const packedAccountCases = Object.freeze(['bootstrap', 'padded-adopted', 'installed-explicit']);
export const packedAccountMembers = Object.freeze([
  'scripts/fixtures/packed-account-construction.mjs',
  'scripts/fixtures/record-approval/scoped-fds.fixture.mjs',
]);

type AccountCase = {
  id: unknown; complete: unknown; hostOpenCalls: unknown; firstClose: unknown; firstCloseCalls: unknown;
  primary?: unknown; cleanup: unknown; beforeCloseRecorded: unknown; aliveScopedFD: unknown; rows: unknown;
  ref: unknown; resultName: unknown; originalAccountRetained?: unknown; accountId?: unknown; rawBytes?: number;
  canonicalAccountUnchanged?: unknown; sameLiveHost?: unknown; currentControls?: unknown;
};
type AccountOutcome = {
  case: unknown; pid: number; complete: unknown; primary?: unknown; cleanup: unknown; cases: AccountCase[];
};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type CommandResult = {
  pid: number; code: number | null; signal?: NodeJS.Signals | null; stdout: string; timedOut?: boolean;
};
type AccountRecord = {
  status: string; completed: boolean; unexecutedReason?: string;
  startedAt?: string; endedAt?: string; command?: string; timeoutMs?: number; args?: string[]; cwd?: string;
  pid?: number; exitCode?: number | null; signal?: NodeJS.Signals | null;
  actual?: AccountOutcome; error?: Failure; partial?: unknown[]; progress?: unknown; cleanup?: Failure[];
};
type RunnerOptions = {
  prepared: {manifest: BenchmarkPackageManifest; manifestPath: string; consumer: string};
  root: string; repository: string;
  command: (executable: string, args: string[], options: {cwd: string; env: NodeJS.ProcessEnv; name: string; timeout: number}) =>
    CommandResult | PromiseLike<CommandResult>;
  report: {account?: AccountRecord}; cleanup: unknown[];
  verifyPackages?: (...args: Parameters<typeof verifyNodeBenchmarkPackages>) => unknown;
};

export function assertPackedAccountOutcome(actual: AccountOutcome, pid: number) {
  assert.equal(actual.case, 'packed-account-construction');
  assert.equal(actual.pid, pid); assert.equal(actual.complete, true);
  assert.equal(actual.primary, undefined); assert.deepEqual(actual.cleanup, []);
  assert.deepEqual(actual.cases.map(row => row.id), packedAccountCases);
  for (const row of actual.cases) {
    assert.equal(row.complete, true); assert.equal(row.hostOpenCalls, 1);
    assert.equal(row.firstClose, 'returned'); assert.equal(row.firstCloseCalls, 1);
    assert.equal(row.primary, undefined); assert.deepEqual(row.cleanup, []);
    assert.equal(row.beforeCloseRecorded, true);
    assert.deepEqual(row.aliveScopedFD, {before: 0, after: 0});
    assert.deepEqual(row.rows, [{n: 7}]);
    assert(row.ref && typeof row.resultName === 'string' && row.resultName.length);
  }
  const [first, padded, installed] = actual.cases;
  assert.equal(first.originalAccountRetained, true);
  assert.equal(first.accountId, 'local-cli');
  assert.equal(padded.accountId, 'operator');
  assert(padded.rawBytes! > 1048576); assert.equal(padded.canonicalAccountUnchanged, true);
  assert.equal(padded.originalAccountRetained, true);
  assert.equal(installed.accountId, 'packed-account-operator');
  assert(installed.rawBytes! > 1048576); assert.equal(installed.sameLiveHost, true);
  assert.equal(installed.originalAccountRetained, true);
  assert.deepEqual(installed.currentControls, {
    sameAccountRestriction: {code: 'ResultAccessDenied', sameAccountId: true, rowsYielded: 0},
    changedAccount: {code: 'ResultAccessDenied', differentAccountId: true, rowsYielded: 0},
    restoredRows: [{n: 7}],
  });
}

// The default verifier is the existing exact-source/tarball/installed-software
// verifier. The optional port is used only by routing tests, never by the runner.
export async function runPackedAccountControls({prepared, root, repository, command,
  report, cleanup, verifyPackages = verifyNodeBenchmarkPackages}: RunnerOptions) {
  const record = report.account;
  assert(record && typeof command === 'function');
  assert(isAbsolute(root) && isAbsolute(repository) && isAbsolute(prepared.consumer));
  const collection = join(root, 'collection'), application = join(collection, 'account-controls');
  await mkdir(application, {recursive: true, mode: 0o700});
  const prefix = join(collection, 'account-controls');
  const software = join(prepared.consumer, 'node_modules'), alias = join(application, 'node_modules');
  let primary: unknown, linked = false;
  const ownCleanup: unknown[] = [];
  Object.assign(record, {status: 'running', completed: false, startedAt: new Date().toISOString(),
    command: process.execPath, timeoutMs: 120000});
  delete record.unexecutedReason;
  try {
    await verifyPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
    for (const path of packedAccountMembers) {
      await mkdir(dirname(join(application, path)), {recursive: true});
      await copyFile(join(repository, path), join(application, path));
    }
    await writeFile(join(application, 'package.json'), '{"private":true,"type":"module"}\n', {flag: 'wx'});
    const home = join(application, 'home'); await mkdir(home);
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home,
      PATH: [dirname(process.execPath), '/usr/bin', '/bin'].join(':'),
      ACTQL_TEST_ACCOUNT_ADOPTER: join(repository, 'scripts/fixtures/native-account-control-adoption.mjs')};
    delete env.ACTQL_PACKED_CLIENT_PACKAGES;
    await symlink(software, alias, 'dir'); linked = true;
    const args = [join(application, packedAccountMembers[0]), prefix];
    Object.assign(record, {args, cwd: application});
    const observed = await command(process.execPath, args,
      {cwd: application, env, name: 'account-controls', timeout: 120000});
    Object.assign(record, {pid: observed.pid, exitCode: observed.code, signal: observed.signal ?? null});
    assert.equal(observed.code, 0); assert.equal(observed.signal ?? null, null);
    const actual = JSON.parse(observed.stdout.trim()) as AccountOutcome;
    record.actual = actual;
    assertPackedAccountOutcome(actual, observed.pid);
    record.completed = true; record.status = 'passed';
  } catch (error) {
    primary = error;
    const observed = (error as {commandResult?: CommandResult}).commandResult;
    record.status = observed?.timedOut === true || (error as NodeJS.ErrnoException).code === 'ETIMEDOUT' ? 'timeout' : 'failed';
    record.error = nodeBenchmarkFailure(error);
    if (observed) Object.assign(record, {pid: observed.pid, exitCode: observed.code ?? null, signal: observed.signal ?? null});
    // Same-child pre-close facts remain evidence even when a first close or
    // the final stdout is unobserved. Neither timeout nor exit implies cleanup.
    record.partial = [];
    for (const id of packedAccountCases) try {
      const partial = JSON.parse(await readFile(`${prefix}-${id}.pending.json`, 'utf8'));
      if (partial.pid === record.pid) record.partial.push(partial);
    } catch { /* Preserve the original command/validation failure. */ }
    try {
      const progress = JSON.parse(await readFile(`${prefix}.progress.json`, 'utf8'));
      if (progress.pid === record.pid) record.progress = progress;
    }
    catch { /* Missing progress is not a successful completion. */ }
  } finally {
    if (linked) try {assert.equal(await readlink(alias), software); await unlink(alias);}
    catch (error) {ownCleanup.push(error);}
    try {await verifyPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);}
    catch (error) {ownCleanup.push(error);}
    record.endedAt = new Date().toISOString();
    record.cleanup = ownCleanup.map(nodeBenchmarkFailure);
    cleanup.push(...ownCleanup);
    if (ownCleanup.length) {record.completed = false; if (record.status === 'passed') record.status = 'failed';}
    try {await writeFile(`${prefix}.runner.observation.json`, JSON.stringify(record, null, 2) + '\n');}
    catch (error) {ownCleanup.push(error); cleanup.push(error); record.completed = false; record.status = 'failed';}
  }
  if (primary !== undefined) throw primary;
  if (ownCleanup.length) throw new AggregateError(ownCleanup, 'PackedAccountCleanupUnconfirmed');
}
