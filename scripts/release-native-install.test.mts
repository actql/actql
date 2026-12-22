// Own-process mechanism and inert selection tests, not Native/Host runtime or
// public installation. Full genuine supplier/Remote acceptance stays separate.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {registerHooks} from 'node:module';
import test from 'node:test';
import {nativeCliReleaseInstallSelection, nativeReleaseInstallSelection, nativeStandaloneEnvironment, readInstalledPythonSdkPair, requireCrossClientManifest} from './release-native-install.mjs';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {writeInertSdkCandidate} from './fixtures/release-python-wheels.mjs';
import {releaseConsumerDestination} from './release-public-install.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {runNativeStandaloneInstall} from './test-native-standalone-install.mjs';
import {finiteValuesOperatorAccount} from './test-native-local-source-result.mjs';

test('Native fixed consumer selects only explicit shared clients without replacing either artifact input', () => {
  const original = nativeCliReleaseInstallSelection(['native', 'node']);
  assert.equal(original.sharedClients, false);
  const shared = nativeCliReleaseInstallSelection(['native', 'node', '--shared-clients']);
  assert.deepEqual(shared, {...original, sharedClients: true});
  const verified = nativeCliReleaseInstallSelection(['native', 'node', '--verified-remote-http']);
  assert.deepEqual(verified, {...shared, verifiedRemoteHttp: true});
  const cliSha256 = 'a'.repeat(64), nodeSha256 = 'b'.repeat(64);
  const python = nativeCliReleaseInstallSelection(['native', 'node', '--python-sdk', 'sdk', cliSha256, nodeSha256, 'remote/preparation.json']);
  assert.deepEqual(python, {...original, pythonSdk: {directory: join(process.cwd(), 'sdk'), cliSha256, nodeSha256,
    remotePreparation: join(process.cwd(), 'remote/preparation.json')}});
  const ordinary = nativeCliReleaseInstallSelection(['native', 'node', '--python-sdk-ci', 'sdk', cliSha256, nodeSha256, 'remote/preparation.json']);
  assert.deepEqual(ordinary, {...python, pythonSdk: {...python.pythonSdk, sourceVersion: true}});
  assert.throws(() => nativeCliReleaseInstallSelection(['native', 'node', '--python-sdk', 'sdk', 'main', nodeSha256, 'remote/preparation.json']),
    /Expected a fixed release manifest digest/u);
  assert.throws(() => nativeCliReleaseInstallSelection(['native', 'node', '--python-sdk', 'sdk', cliSha256, nodeSha256]), /usage:/u);
  for (const input of [undefined, [], ['native'], ['', 'node'], ['native', 1],
    ['native', 'node', '--fallback'], ['native', 'node', '--shared-clients', '--shared-clients']]) {
    assert.throws(() => nativeCliReleaseInstallSelection(input as Parameters<typeof nativeCliReleaseInstallSelection>[0]));
  }
});

test('Cross-client acceptance rejects a changed manifest against the producer digest', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-cross-manifest-'));
  t.after(() => rm(root, {recursive: true}));
  const original = '{"sourceSha":"original"}\n';
  const digest = createHash('sha256').update(original).digest('hex');
  const manifest = join(root, 'release.json');
  await writeFile(manifest, original);
  await requireCrossClientManifest(root, digest);
  await writeFile(manifest, '{"sourceSha":"replacement"}\n');
  await assert.rejects(requireCrossClientManifest(root, digest), /differs from the original candidate/u);
});

test('Cross-client acceptance admits only the identical SDK wheel from the two original candidate downloads', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-sdk-cross-pair-'));
  t.after(() => rm(root, {recursive: true}));
  for (const changed of [false, true]) {
    const input = join(root, `input-${changed}`), downloads = join(root, `downloads-${changed}`);
    const source = 'a'.repeat(40), version = changed ? '0.0.3' : '0.0.1';
    const candidate = await writeInertSdkCandidate(input, 'python3', {source, version,
      ...(changed ? {changeDarwin: wheel => Buffer.concat([wheel, Buffer.from('change')])} : {})});
    await mkdir(downloads);
    for (const producer of candidate.pair.producers) {
      const platform = join(downloads, producer.platform); await mkdir(platform);
      const zip = await openArtifactZip(join(input, `${producer.platform}.zip`), {expectedSha256: producer.archiveSha256});
      try {
        for (const name of ['acceptance.json', candidate.file]) await writeFile(join(platform, name), await zip.read(name));
      } finally {await zip.close();}
    }
    if (changed) {
      await assert.rejects(readInstalledPythonSdkPair(downloads, source, version), /identical SDK wheel bytes/u);
    } else {
      const original = await readInstalledPythonSdkPair(downloads, source, version);
      assert.deepEqual(await readFile(original.path), candidate.wheel);
      assert.notEqual(original.receiptSha256.linux, original.receiptSha256.darwin);
      await assert.rejects(readInstalledPythonSdkPair(downloads, source, '0.0.2'), /original SDK receipt and wheel only/u);
      await rm(join(downloads, 'darwin-arm64'), {recursive: true});
      await assert.rejects(readInstalledPythonSdkPair(downloads, source, version), /Both SDK artifact downloads are required/u);
    }
  }
});

test('Native public consumer: explicit fixed digest target and fresh Node-free child environment have no fallback or credential input', async () => {
  const selected = nativeReleaseInstallSelection(['fixed', 'a'.repeat(64), 'native', 'host', '/new/consumer']);
  assert.equal(selected.kind, 'public-native-standalone'); assert.equal(selected.targetId, 'native');
  for (const input of [[], ['fixed'], ['fixed', 'HEAD', 'native', 'host', '/new'],
    ['fixed', 'a'.repeat(64), 'same', 'same', '/new'], ['fixed', 'a'.repeat(64), 'native', 'host', '/new', '--fallback']])
    assert.throws(() => nativeReleaseInstallSelection(input));
  const env = nativeStandaloneEnvironment({PATH: '/old/node:/old/compiler', HOME: '/old', NODE_OPTIONS: '--require old',
    DYLD_INSERT_LIBRARIES: '/old', LD_PRELOAD: '/old', ACTQL_NATIVE_LOCAL_RUNTIME: '/old', NPM_TOKEN: 'secret', LANG: 'C'}, '/new');
  assert.deepEqual(env, {PATH: '', HOME: '/new/home', TMPDIR: '/new/tmp', LANG: 'C'});
  await assert.rejects(runNativeStandaloneInstall([]), /usage:/u);
});

test('Native public consumer: external destination refuses source aliases and an earlier installation', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-destination-')); t.after(() => rm(root, {recursive: true}));
  const source = join(root, 'source'), outside = join(root, 'outside'), alias = join(root, 'alias');
  await mkdir(source); await mkdir(outside); await symlink(source, alias);
  await assert.rejects(releaseConsumerDestination(join(alias, 'new'), [source]), /physically outside/u);
  await assert.rejects(releaseConsumerDestination(outside, [source]), /already exists/u);
  assert.equal(await releaseConsumerDestination(join(outside, 'new'), [source]), join(await realpath(outside), 'new'));
});

test('Native public consumer: SAME own child acknowledges an actual live closed descriptor observation; held reader stays failed', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-observer-')); t.after(() => rm(root, {recursive: true}));
  const state = join(root, 'state'); await mkdir(state);
  const script = "const fs=require('node:fs');const held=process.argv[2]==='held';const fd=fs.openSync(process.argv[1],'w');if(!held)fs.closeSync(fd);process.stdin.setEncoding('utf8');process.stdin.once('data',v=>{if(held)fs.closeSync(fd);if(v==='observed\\n')console.log(JSON.stringify({stage:'close-observation-ack',pid:process.pid}));else process.exitCode=2;process.stdin.destroy();});console.log(JSON.stringify({stage:'closed',pid:process.pid,clientCloseReturned:true,hostCloseReturned:true}));";
  const options = {cwd: root, env: {PATH: '', HOME: root}, state};
  const actual = await runNativeInstallCommand(process.execPath, ['-e', script, join(state, 'closed'), 'closed'], options);
  assert.equal(actual.close!.aliveAfterClose, true); assert.equal(actual.close!.scopedStateFd0, true);
  assert.equal(actual.closeObservationAcknowledged, true);
  await assert.rejects(runNativeInstallCommand(process.execPath, ['-e', script, join(state, 'held'), 'held'], options),
    failure => (failure as {commandRecord: typeof actual}).commandRecord.closeObservationFailure &&
      (failure as {commandRecord: typeof actual}).commandRecord.code === 2);
  const missing = await runNativeInstallCommand(join(root, 'no-binary'), [], {cwd: root, env: {PATH: ''}, expectedError: 'ENOENT'});
  assert.equal(missing.spawnFailure, 'ENOENT');
});

type FixtureBindings = Record<string, Record<string, unknown>>;
type Authorization = NonNullable<
  Parameters<typeof import('@actql/local-node/http-host')['openInstalledRemoteHttpHost']>[0]['authorization']
>;
type Account = ReturnType<typeof finiteValuesOperatorAccount>;
const fixtureAccountBytes = (omitted?: Permission) =>
  Buffer.from(JSON.stringify(finiteValuesOperatorAccount(omitted, true)));
let releaseFixtureSequence = 0;

async function runReleaseFixture(name: 'release-native-host' | 'release-native-host-authorization', ports: FixtureBindings) {
  const entry = new URL('./fixtures/' + name + '.mjs', import.meta.url);
  entry.searchParams.set('test', String(++releaseFixtureSequence));
  const key = Symbol.for(entry.href);
  const globals = globalThis as typeof globalThis & {[key: symbol]: FixtureBindings};
  const bindings = ports;
  globals[key] = bindings;
  const hooks = registerHooks({resolve(specifier, context, next) {
    const port = context.parentURL === entry.href ? bindings[specifier] : undefined;
    if (port === undefined) return next(specifier, context);
    const source = 'const port = globalThis[Symbol.for(' + JSON.stringify(entry.href) + ')][' +
      JSON.stringify(specifier) + '];\n' + Object.keys(port).map(name => 'export const ' + name + ' = port.' + name + ';').join('\n');
    return {url: 'data:text/javascript,' + encodeURIComponent(source), shortCircuit: true};
  }});
  try {
    await import(entry.href);
  } finally {
    hooks.deregister();
    delete globals[key];
  }
}

async function positiveAuthorization() {
  const reached = Error('Original Release fixture reached Host open');
  const originalArgv = process.argv;
  let authorization: Authorization | undefined;
  try {
    // This probe checks the policy used when opening an already adopted Host.
    process.argv = [...originalArgv.slice(0, 2), 'unused-native-executable', '--shared-saved-restart'];
    await assert.rejects(runReleaseFixture('release-native-host', {
      'node:fs/promises': {
        readFile: async (name: string) => {
          assert(name.endsWith('/host-state/source/account.json'));
          return fixtureAccountBytes();
        },
        mkdir: () => assert.fail('Host open must precede client preparation'),
        writeFile: () => assert.fail('Host open must precede client preparation'),
      },
      '@actql/node': {connect: () => assert.fail('Client must follow Host open')},
      '@actql/local-node/http-host': {openInstalledRemoteHttpHost: (options: {authorization: Authorization}) => {
        authorization = options.authorization;
        throw reached;
      }},
    }), error => error === reached);
  } finally {
    process.argv = originalArgv;
  }
  assert.ok(authorization);
  return authorization;
}

test('Native public consumer: Remote operator grants only current-principal pure submission and separate Run/main reads', async () => {
  const authorization = await positiveAuthorization();
  assert.equal(authorization.principal, 'operator');
  assert.equal(authorization.connection, 'cli');
  assert.equal(authorization.realization, 'source-free-values');
  assert.equal(authorization.currentAccount('foreign'), undefined);
  const account: Account = JSON.parse(Buffer.from(authorization.currentAccount('operator')!).toString('utf8'));
  assert.equal(account.version, 'actql-execution-account-config/0.1');
  assert.equal(account.account_id, 'operator');
  assert.deepEqual(account.entries.map(entry => [entry.entry_id, entry.resource.any_of, entry.operation.any_of]), [
    ['cancel', ['run'], ['cancel']],
    ['compute-write', ['source-free-values'], ['write']],
    ['publish', ['run'], ['publish', 'submit']],
    ['result-main-read', ['result/main'], ['read']],
    ['run-read', ['run'], ['read']],
  ]);
  for (const entry of account.entries) {
    assert.deepEqual(entry.principal, {any_of: ['operator']});
    assert.deepEqual(entry.connection, {any_of: ['cli']});
    assert.equal(entry.outcome, 'allow');
    assert.deepEqual(entry.exclusions, []);
  }
});

type Permission = 'run-read' | 'result-main-read';
type TrialPorts = {
  start?: (omitted: Permission) => void;
  closeClient?: () => void;
  read?: (options: {signal: AbortSignal}) => unknown;
  selectResult?: () => void;
  afterDeniedLookup?: () => void;
  sleep?: (milliseconds: number, value: unknown, options: {signal: AbortSignal}) => unknown;
};
type TrialReceipt = {
  omitted: Permission; computes: number; rows?: {id: number}[];
  clientCloseReturned: boolean; serverCloseReturned: boolean; hostCloseReturned: boolean;
  denials: {operation: string; code: string; rowsYielded?: number}[];
  resultReadAttempts?: number; pendingResultReads?: unknown[];
};
const resultDenied = () => Object.assign(Error('ResultAccessDenied'), {code: 'ResultAccessDenied', rowsYielded: 0});

function authorizationTrial({start, closeClient, read, selectResult, afterDeniedLookup,
  sleep = () => assert.fail('Unselected retry delay')}: TrialPorts = {}) {
  const permissions: {omitted: Permission; authorization: Authorization}[] = [], closed: string[] = [];
  let receipts: TrialReceipt[] = [], omitted: Permission, observe: Authorization['observe'];
  const ref = {namespaceId: 'local-example', authorityScopeCid: 'sha256:' + '1'.repeat(64),
    runDefinitionCid: 'sha256:' + '2'.repeat(64)};
  const status = () => {
    if (omitted === 'run-read') throw Object.assign(Error('ClientConnectionDenied'), {code: 'ClientConnectionDenied'});
    return {status: 'succeeded'};
  };
  const execution = {ref, wait: async () => status(), status: async () => status(), result(name: string) {
    assert.equal(name, 'main');
    selectResult?.();
    return {async all(options: {signal: AbortSignal}) {
      if (omitted === 'result-main-read') throw resultDenied();
      return read === undefined ? [{id: 1}, {id: 2}] : read(options);
    }, async describe() {throw resultDenied();}};
  }};
  const run = () => runReleaseFixture('release-native-host-authorization', {
    'node:fs/promises': {
      readFile: async (name: string) => {
        if (name.endsWith('/source/account.json')) {
          const selected = name.endsWith('/run-read/source/account.json') ? 'run-read' : 'result-main-read';
          assert(name.endsWith('/' + selected + '/source/account.json'));
          return fixtureAccountBytes(selected);
        }
        return Buffer.alloc(0);
      },
      writeFile: async (path: string, body: string) => {
        assert.equal(path, 'native-host-authorization.json');
        receipts = JSON.parse(body).receipts;
      },
    },
    'node:timers/promises': {setTimeout: sleep},
    'node:https': {createServer: () => ({
      listen(_port: number, _host: string, ready: () => void) {ready();},
      address: () => ({port: 1234}),
      closeAllConnections() {},
      close(done: () => void) {closed.push('server'); done();},
    })},
    '@actql/local-node/http-host': {openInstalledRemoteHttpHost: async (options: {
      directory: string; authorization: Authorization;
    }) => {
      omitted = options.directory.endsWith('/run-read') ? 'run-read' : 'result-main-read';
      observe = options.authorization.observe;
      permissions.push({omitted, authorization: options.authorization});
      return {handler() {}, async close() {closed.push('host');}};
    }},
    '@actql/node': {connect: async () => ({
      newSubmission: () => ({original: true}),
      async startSource() {
        start?.(omitted);
        observe?.('physical_start_reserved', {ref}, {signal: new AbortController().signal});
        return execution;
      },
      async close() {closed.push('client'); closeClient?.();},
      async attach() {status(); return {ref};},
      async lookupSubmission() {
        if (omitted === 'run-read') afterDeniedLookup?.();
        status();
        return {kind: 'ready', admission: {ref}};
      },
    })},
  });
  return {run, permissions, closed, receipts: () => receipts};
}

test('Native public consumer: installed denial controls remove only the selected independent read permission', async () => {
  const positive = await positiveAuthorization();
  const trial = authorizationTrial();
  await trial.run();
  assert.deepEqual(trial.permissions.map(value => value.omitted), ['run-read', 'result-main-read']);
  for (const {omitted, authorization} of trial.permissions) {
    const expected: Account = JSON.parse(Buffer.from(positive.currentAccount('operator')!).toString('utf8'));
    expected.entries = expected.entries.filter(entry => entry.entry_id !== omitted);
    assert.equal(authorization.currentAccount('foreign'), undefined);
    assert.deepEqual(JSON.parse(Buffer.from(authorization.currentAccount('operator')!).toString('utf8')), expected);
  }
  assert.deepEqual(trial.receipts().map(({computes, denials}) => ({computes, denials})), [
    {computes: 1, denials: ['wait', 'status', 'attach', 'lookup-submission']
      .map(operation => ({operation, code: 'ClientConnectionDenied'}))},
    {computes: 1, denials: [{operation: 'read', code: 'ResultAccessDenied', rowsYielded: 0},
      {operation: 'result-describe', code: 'ResultAccessDenied'}]},
  ]);
});

test('Native public consumer: authorization exercise preserves rejection presence and original cleanup aggregate', async () => {
  for (const primary of [undefined, null, false, 0, 'original primitive', new Error('original failure')]) {
    for (const cleanupFailure of [false, true, 2]) {
      const cleanup = cleanupFailure === 2 ? undefined : new Error('original client cleanup');
      const trial = authorizationTrial({start() {throw primary;},
        selectResult() {assert.fail('rejected start cannot read a Result');},
        closeClient() {if (cleanupFailure) throw cleanup;}});
      const outcome = await trial.run().then(
        value => ({rejected: false as const, value}), reason => ({rejected: true as const, reason}));
      assert.equal(outcome.rejected, true, 'undefined rejection must not resolve');
      if (cleanupFailure) {
        assert(outcome.reason instanceof AggregateError);
        assert.equal(outcome.reason.errors.length, 2);
        assert.equal(outcome.reason.errors[0], primary);
        assert.equal(outcome.reason.errors[1], cleanup);
      } else assert.equal(outcome.reason, primary);
      assert.deepEqual(trial.closed, ['client', 'server', 'host']);
      const [receipt] = trial.receipts();
      assert.equal(receipt.computes, 0);
      assert.equal(receipt.clientCloseReturned, !cleanupFailure);
      assert.equal(receipt.serverCloseReturned, true);
      assert.equal(receipt.hostCloseReturned, true);
    }
  }
});

test('Native public consumer: Result readiness polls only the original Result under one finite deadline', async t => {
  const abort = Error('fixture deadline'), nextPermission = Error('first permission case completed');
  const originalTimeout = AbortSignal.timeout;
  let selectDeadline = false, signal = {aborted: false, throwIfAborted() {if (this.aborted) throw abort;}};
  let deadlines = 0, sleeps = 0, reads = 0, selected = 0;
  t.mock.method(AbortSignal, 'timeout', (milliseconds: number) => {
    if (!selectDeadline) return originalTimeout(milliseconds);
    assert.equal(milliseconds, 30_000);
    deadlines++;
    return signal;
  });
  const reset = () => {
    selectDeadline = false;
    signal = {...signal, aborted: false};
    deadlines = 0; sleeps = 0; reads = 0; selected = 0;
  };
  const trial = (read: () => unknown) => authorizationTrial({
    start(permission) {if (permission === 'result-main-read') throw nextPermission;},
    afterDeniedLookup() {selectDeadline = true;},
    selectResult() {selected++;},
    sleep(milliseconds, value, options) {
      assert.equal(milliseconds, 100); assert.equal(value, undefined); assert.equal(options.signal, signal); sleeps++;
    },
    read(options) {assert.equal(options.signal, signal); reads++; return read();},
  });

  const rows = [{id: 1}, {id: 2}];
  const accepted = trial(() => {if (reads < 3) throw resultDenied(); return rows;});
  await assert.rejects(accepted.run(), error => error === nextPermission);
  const [receipt] = accepted.receipts();
  assert.deepEqual(receipt.rows, rows);
  assert.deepEqual({deadlines, sleeps, reads, selected}, {deadlines: 1, sleeps: 2, reads: 3, selected: 1});
  assert.equal(receipt.resultReadAttempts, 3);
  assert.deepEqual(receipt.pendingResultReads, [1, 2].map(attempt =>
    ({attempt, code: 'ResultAccessDenied', rowsYielded: 0})));
  assert.deepEqual(receipt.denials.map(row => row.operation), ['wait', 'status', 'attach', 'lookup-submission']);

  for (const error of [Object.assign(resultDenied(), {code: 'ResultUnavailable'}),
    Object.assign(resultDenied(), {rowsYielded: 1}), Error('unexpected')]) {
    reset();
    await assert.rejects(trial(() => {throw error;}).run(), actual => actual === error);
    assert.deepEqual({reads, sleeps}, {reads: 1, sleeps: 0});
  }
  reset();
  const failure = resultDenied(), exhausted = trial(() => {throw failure;});
  await assert.rejects(exhausted.run(), error => error === failure);
  assert.deepEqual({deadlines, sleeps, reads, selected}, {deadlines: 1, sleeps: 299, reads: 300, selected: 1});
  assert.equal(exhausted.receipts()[0].resultReadAttempts, 300);
  reset();
  await assert.rejects(trial(() => {signal.aborted = true; throw failure;}).run(), error => error === failure);
  assert.deepEqual({reads, sleeps}, {reads: 1, sleeps: 0});
  reset(); signal.aborted = true;
  await assert.rejects(trial(() => assert.fail('expired deadline cannot read')).run(), error => error === abort);
  assert.deepEqual({reads, sleeps}, {reads: 0, sleeps: 0});
});
