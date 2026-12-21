// Runs inside the existing tarball consumer, using its one installed pack set.
// The same acceptance helper and fresh-process driver back the source tests.
import assert from 'node:assert/strict';
import {execFile, spawnSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {access, mkdir, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {canonical, loadTwoSourceFixtures, installTwoSourceFixtures}
  from './two-source-public-query.mjs';

type Provider = ReturnType<ReturnType<typeof import('./two-source-public-query.mjs').observeTwoSourceProvider>['snapshot']>;
type Journal = ReturnType<typeof import('./two-source-public-query.mjs').readTwoSourceJournal>;
type ReaderClosures =
  Awaited<ReturnType<typeof import('./two-source-public-query.mjs').verifyTwoSourceRetained>>['readerClosures'];
type ChildReport = {cases?: number; provider: Provider; readerClosures?: ReaderClosures;
  journal?: Journal; refusalCode?: string; pid?: number; starts?: number; ref?: unknown;
  status?: {status: string; control?: {physical_stop?: string}}};
type ChildCommand = {action: string; caseName: string; status: number | null; signal: NodeJS.Signals | null;
  expectedSignal: NodeJS.Signals | null; elapsedMs: number; error: string | null};
type Summary = {
  status: 'running' | 'passed' | 'failed';
  runtime: {client: string; httpHost: string; localProvider: string; toolchainAvailable: boolean};
  commands: ChildCommand[];
  observations: Record<string, ChildReport>;
  publicSuccessCases?: number; freshRetainedCases?: number; recoveryAndFailureScenarios?: number;
};

assert.equal(typeof connect, 'function');
assert.equal(typeof openInstalledRemoteHttpHost, 'function');
assert.equal((spawnSync('moon', ['version']).error as NodeJS.ErrnoException | undefined)?.code, 'ENOENT');
const root = resolve('two-source-acceptance');
const fixtureDirectory = resolve('two-source-fixtures');
const driver = fileURLToPath(new URL('./two-source-restart.mjs', import.meta.url));
const duckdbPackage = fileURLToPath(new URL(
  './node_modules/@actql/local-node/package.json', import.meta.url));
const duckdb = createRequire(duckdbPackage)('@duckdb/node-api');
const reportPath = resolve('two-source-packed-report.json');
const summary: Summary = {status: 'running', runtime: {
  client: '@actql/node', httpHost: '@actql/local-node/http-host',
  localProvider: '@actql/local-node', toolchainAvailable: false,
}, commands: [], observations: {}};
const persist = () => writeFile(reportPath, JSON.stringify(summary, null, 2) + '\n');
await persist();
try {
  const fixture = await loadTwoSourceFixtures(fixtureDirectory);
  const installation = await installTwoSourceFixtures({root, fixture, duckdb});
  await mkdir(root, {recursive: true});
  for (const name of ['remote.key', 'remote.crt']) {
    await writeFile(resolve(root, name), await readFile(name));
  }
  const keys = generateKeyPairSync('ed25519');
  const authorization = {
    accountConfiguration: canonical({version: 'actql-execution-account-config/0.1',
      account_id: 'two-source-host', entries: [{entry_id: 'allow-owned-test-run',
        outcome: 'allow', principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['write']}, exclusions: []},
      {entry_id: 'read-owned-test-run-results', outcome: 'allow',
        principal: {any_of: [userInfo().username]},
        connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['result/joined', 'result/single_source', 'run']},
        operation: {any_of: ['read']}, exclusions: []}]}),
    reviewers: [{keyId: 'fixture-reviewer-key', reviewerId: 'fixture-reviewer',
      principalId: 'fixture-reviewer', publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    hostKey: {keyId: 'fixture-host-key', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
  };
  const configuration = resolve(root, 'two-source-configuration.json');
  await writeFile(configuration, JSON.stringify({root, fixtureDirectory, installation,
    authorization, runtime: {sdk: '@actql/node', local: '@actql/local-node/http-host',
      embeddedLocal: false, duckdbPackage}}, null, 2) + '\n');
  async function runChild(action: string, caseName = action, expectedSignal?: NodeJS.Signals) {
    const started = performance.now();
    const result = spawnSync(process.execPath, [driver, configuration, action, caseName],
      {encoding: 'utf8', timeout: 90_000, killSignal: 'SIGKILL', maxBuffer: 8 * 1024 * 1024});
    summary.commands.push({action, caseName, status: result.status,
      signal: result.signal, expectedSignal: expectedSignal ?? null,
      elapsedMs: performance.now() - started, error: (result.error as NodeJS.ErrnoException | undefined)?.code ?? null});
    await persist();
    if (result.stdout) process.stdout.write(result.stdout);
    if (result.stderr) process.stderr.write(result.stderr);
    assert.equal(result.error, undefined, `${caseName}/${action}`);
    assert.equal(result.signal, expectedSignal ?? null, `${caseName}/${action}`);
    assert.equal(result.status, expectedSignal ? null : 0, `${caseName}/${action}`);
    const observation: ChildReport = JSON.parse(await readFile(resolve(root,
      `${caseName}.${action}.json`), 'utf8'));
    summary.observations[`${caseName}/${action}`] = observation;
    await persist();
    return observation;
  }

  const first = await runChild('public-success');
  assert.equal(first.cases, 12);
  const retained = await runChild('retained');
  assert.equal(retained.cases, 12);
  assert.deepEqual(retained.provider.sourceProviderOpens, []);
  assert.equal(retained.provider.sourceIo, 0);
  assert.deepEqual(retained.readerClosures!.map(item => `${item.mode}/${item.variant}`).sort(),
    ['https/broad-text', 'https/distinct', 'local/broad-text', 'local/distinct']);
  for (const item of retained.readerClosures!) {
    assert.equal(item.closedReader.state, 'prefix');
    assert.equal(item.closedReader.rowsYielded, 1);
    assert.equal(item.continuingReader.state, 'complete');
    assert.equal(item.continuingReader.rowsYielded, fixture.expected.rows.length);
    assert.notEqual(item.closedReader.attemptId, item.continuingReader.attemptId);
  }
  for (const [name, action, dispatchReserved = 1] of [
    ['before-dispatch', 'recover-exact', 0],
    ['local-before-dispatch', 'recover-exact', 0],
    ['exact-inventory', 'recover-exact'],
    ['local-exact-inventory', 'recover-exact'],
    ['changed-second-binding', 'recover-changed-binding'],
    ['local-changed-second-binding', 'recover-changed-binding'],
    ['changed-second-generation', 'recover-changed-generation'],
    ['local-changed-second-generation', 'recover-changed-generation'],
  ] as const) {
    const crashed = await runChild('crash-before', name, 'SIGKILL');
    assert.equal(crashed.journal![0].dispatch_reserved, dispatchReserved);
    assert.equal(crashed.journal![0].physical_start_reserved, 0);
    assert.deepEqual(crashed.provider.sourceProviderOpens, []);
    await runChild(action, name);
  }
  for (const [name, action] of [['changed-second-binding', 'recover-changed-binding'],
    ['changed-second-generation', 'recover-changed-generation']]) {
    assert.equal(summary.observations[`local-${name}/${action}`].refusalCode,
      summary.observations[`${name}/${action}`].refusalCode,
      'packed Local and HTTPS expose the same definitive refusal');
  }
  for (const name of ['local-named-source-before-dispatch', 'named-source-before-dispatch']) {
    const crashed = await runChild('crash-before', name, 'SIGKILL');
    const resumed = await runChild('recover-exact', name);
    const cold = await runChild('verify-source', name);
    assert.equal(new Set([crashed.pid, resumed.pid, cold.pid]).size, 3);
    assert.equal(resumed.starts, 1);
    assert.equal(resumed.provider.sourceReadSessions, 2);
    assert.equal(cold.starts, 0);
    assert.equal(cold.provider.sourceIo, 0);
    assert.deepEqual(cold.journal, resumed.journal);
  }
  await runChild('crash-before', 'concurrent-replay', 'SIGKILL');
  const race = ['first', 'second'].map(lane => {
    const report = resolve(root, `concurrent-replay.recover-concurrent.${lane}.json`);
    const started = performance.now();
    const child = promisify(execFile)(process.execPath, [driver, configuration, 'recover-concurrent', 'concurrent-replay', lane],
      {timeout: 90_000, killSignal: 'SIGKILL', maxBuffer: 8 * 1024 * 1024});
    return {lane, report, started, child};
  });
  const finished = Promise.allSettled(race.map(item => item.child));
  const deadline = AbortSignal.timeout(30_000);
  while (!(await Promise.all(race.map(item => access(`${item.report}.ready`).then(() => true, () => false)))).every(Boolean)) {
    await delay(10, undefined, {signal: deadline});
  }
  await writeFile(resolve(root, 'concurrent-replay.release'), '', {flag: 'wx'});
  const settled = await finished;
  const replays: ChildReport[] = [];
  for (const [index, item] of race.entries()) {
    const result = settled[index];
    if (result.status === 'rejected') throw result.reason;
    summary.commands.push({action: 'recover-concurrent', caseName: `concurrent-replay/${item.lane}`,
      status: 0, signal: null, expectedSignal: null, elapsedMs: performance.now() - item.started, error: null});
    const copy: ChildReport = JSON.parse(await readFile(item.report, 'utf8'));
    summary.observations[`concurrent-replay/${item.lane}`] = copy;
    replays.push(copy);
  }
  assert(replays.every(replay => Number.isInteger(replay.pid) && (replay.starts === 0 || replay.starts === 1)));
  assert.equal(new Set(replays.map(replay => replay.pid)).size, 2);
  assert.deepEqual(replays.map(replay => replay.starts).sort(), [0, 1]);
  assert.deepEqual(replays.map(replay => replay.provider.sourceReadSessions).sort(), [0, 2]);
  assert(replays.some(replay => replay.starts === 0 && replay.provider.sourceIo === 0));
  const coldRace = await runChild('verify-concurrent', 'concurrent-replay');
  assert(!replays.some(replay => replay.pid === coldRace.pid), 'a third process reads the same published Run');
  for (const name of ['first-acquisition-crash', 'local-first-acquisition-crash']) {
    const crashed = await runChild('crash-first', name, 'SIGKILL');
    assert.equal(crashed.journal![0].physical_start_reserved, 1);
    assert.equal(crashed.journal![0].physical_close_confirmed, 0);
    assert.equal(crashed.provider.sourceReadSessions, 1);
    for (const action of ['recover-started', 'recover-started-drift']) {
      const resumed = await runChild(action, name);
      assert.deepEqual(resumed.provider.sourceProviderOpens, []);
    }
  }
  for (const name of ['failure-second', 'broad-failure-second']) {
    await runChild('failure-second', name);
    const recovered = await runChild('recover-failure-second', name);
    assert.deepEqual(recovered.provider.sourceProviderOpens, []);
  }
  for (const name of ['cancel-second-boundary', 'broad-cancel-second-boundary']) {
    await runChild('cancel-second-boundary', name);
    const recovered = await runChild('recover-cancelled-second', name);
    assert.deepEqual(recovered.provider.sourceProviderOpens, []);
  }
  for (const name of ['cleanup-retry', 'broad-cleanup-retry']) {
    await runChild('cleanup-retry', name);
    const recovered = await runChild('recover-cleanup-retry', name);
    assert.deepEqual(recovered.provider.sourceProviderOpens, []);
  }
  const repeatedProfile = 'https-same-profile';
  const unstarted = await runChild('crash-before', repeatedProfile, 'SIGKILL');
  assert.equal(unstarted.provider.sourceReadSessions, 0);
  const resumed = await runChild('recover-exact', repeatedProfile);
  assert.equal(resumed.provider.sourceReadSessions, 2);

  for (const name of ['local-changed-tuple', 'https-changed-tuple']) {
    const originalTuple = await runChild('crash-before', name, 'SIGKILL');
    assert.deepEqual(originalTuple.provider.sourceProviderOpens, []);
    const refusedTuple = await runChild('recover-changed-tuple', name);
    assert.deepEqual(refusedTuple.provider.sourceProviderOpens, []);
    assert.equal(refusedTuple.provider.sourceReadSessions, 0);
  }

  for (const name of ['local-values-before-dispatch', 'values-before-dispatch',
    'local-named-values-before-dispatch', 'named-values-before-dispatch']) {
    const accepted = await runChild('crash-before', name, 'SIGKILL');
    const resumed = await runChild('recover-values', name);
    const cold = await runChild('verify-values', name);
    assert.equal(accepted.starts, 0);
    assert.equal(resumed.starts, 1);
    assert.equal(cold.starts, 0);
    assert.equal(new Set([accepted.pid, resumed.pid, cold.pid]).size, 3);
    assert.deepEqual(cold.journal, resumed.journal);
  }

  const repeatedStarted = 'https-same-profile-started';
  const startedCrash = await runChild('crash-first', repeatedStarted, 'SIGKILL');
  assert.equal(startedCrash.starts, 1);
  assert.equal(startedCrash.provider.sourceReadSessions, 1);
  assert.equal(startedCrash.journal?.[0].physical_start_reserved, 1);
  const startedCold = await runChild('recover-started', repeatedStarted);
  assert.notEqual(startedCold.pid, startedCrash.pid);
  assert.deepEqual(startedCold.ref, startedCrash.ref);
  assert.deepEqual(startedCold.journal, startedCrash.journal);
  assert.equal(startedCold.starts, 0);
  assert.deepEqual(startedCold.provider.sourceProviderOpens, []);
  assert.equal(startedCold.provider.sourceIo, 0);
  assert.equal(startedCold.status?.status, 'needs_reconciliation');
  assert.equal(startedCold.status?.control?.physical_stop, 'unknown');

  const delegated = 'https-delegated-source';
  await runChild('combined-crash', delegated, 'SIGKILL');
  const delegatedCold = await runChild('combined-resume', delegated);
  assert.equal(delegatedCold.provider.sourceIo, 0);

  summary.status = 'passed';
  summary.publicSuccessCases = 12;
  summary.freshRetainedCases = 12;
  summary.recoveryAndFailureScenarios = 26;
  console.log('Packed two-source Local/HTTPS success, retained recovery, refusal, failure and cleanup acceptance passed');
} catch (error) {
  summary.status = 'failed';
  throw error;
} finally { await persist(); }
