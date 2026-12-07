// Own-process mechanism and inert selection tests, not Native/Host runtime or
// public installation. Full genuine supplier/Remote acceptance stays separate.
import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readFile, realpath, rm, symlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {registerHooks} from 'node:module';
import test from 'node:test';
import {parse, type AwaitExpression, type CallExpression, type Identifier, type Literal,
  type MemberExpression, type ObjectExpression, type Property} from 'acorn';
import {nativeCliReleaseInstallSelection, nativeReleaseInstallSelection, nativeStandaloneEnvironment} from './release-native-install.mjs';
import {releaseConsumerDestination} from './release-public-install.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {runNativeStandaloneInstall} from './test-native-standalone-install.mjs';

test('Native fixed consumer selects only explicit shared clients without replacing either artifact input', () => {
  const original = nativeCliReleaseInstallSelection(['native', 'node']);
  assert.equal(original.sharedClients, false);
  const shared = nativeCliReleaseInstallSelection(['native', 'node', '--shared-clients']);
  assert.deepEqual(shared, {...original, sharedClients: true});
  const verified = nativeCliReleaseInstallSelection(['native', 'node', '--verified-remote-http']);
  assert.deepEqual(verified, {...shared, verifiedRemoteHttp: true});
  for (const input of [undefined, [], ['native'], ['', 'node'], ['native', 1],
    ['native', 'node', '--fallback'], ['native', 'node', '--shared-clients', '--shared-clients']]) {
    assert.throws(() => nativeCliReleaseInstallSelection(input as Parameters<typeof nativeCliReleaseInstallSelection>[0]));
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
type Authorization = {accountConfiguration: string};
const username = 'native-release-operator';
let releaseFixtureSequence = 0;

async function runReleaseFixture(name: 'release-native-host' | 'release-native-host-authorization', ports: FixtureBindings) {
  const entry = new URL('./fixtures/' + name + '.mjs', import.meta.url);
  entry.searchParams.set('test', String(++releaseFixtureSequence));
  const key = Symbol.for(entry.href);
  const globals = globalThis as typeof globalThis & {[key: symbol]: FixtureBindings};
  const bindings: FixtureBindings = {'node:os': {userInfo: () => ({username})}, ...ports};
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
    process.argv = [...originalArgv.slice(0, 2), 'unused-native-executable'];
    await assert.rejects(runReleaseFixture('release-native-host', {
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
  assert.deepEqual(JSON.parse(authorization.accountConfiguration), {
    version: 'actql-execution-account-config/0.1', account_id: 'native-release-http',
    entries: [{entry_id: 'compute-write', outcome: 'allow',
      principal: {any_of: ['native-release-operator']}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['source-free-values']}, operation: {any_of: ['write']}, exclusions: []},
    {entry_id: 'result-main-read', outcome: 'allow',
      principal: {any_of: ['native-release-operator']}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/main']}, operation: {any_of: ['read']}, exclusions: []},
    {entry_id: 'run-read', outcome: 'allow',
      principal: {any_of: ['native-release-operator']}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['run']}, operation: {any_of: ['read']}, exclusions: []}],
  });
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
  let receipts: TrialReceipt[] = [], omitted: Permission, beforeDispatch: () => void;
  const ref = {runId: 'original-run'};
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
      readFile: async () => Buffer.alloc(0),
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
      directory: string; authorization: Authorization; beforeDispatch: () => void;
    }) => {
      omitted = options.directory.endsWith('/run-read') ? 'run-read' : 'result-main-read';
      beforeDispatch = options.beforeDispatch;
      permissions.push({omitted, authorization: options.authorization});
      return {handler() {}, async close() {closed.push('host');}};
    }},
    '@actql/node': {connect: async () => ({
      newSubmission: () => ({original: true}),
      async startSource() {start?.(omitted); beforeDispatch(); return execution;},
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
    const expected: {entries: {entry_id: string}[]} = JSON.parse(positive.accountConfiguration);
    expected.entries = expected.entries.filter(entry => entry.entry_id !== omitted);
    assert.deepEqual(JSON.parse(authorization.accountConfiguration), expected);
  }
  assert.deepEqual(trial.receipts().map(({computes, denials}) => ({computes, denials})), [
    {computes: 1, denials: ['wait', 'status', 'attach', 'lookup-submission']
      .map(operation => ({operation, code: 'ClientConnectionDenied'}))},
    {computes: 1, denials: [{operation: 'read', code: 'ResultAccessDenied', rowsYielded: 0},
      {operation: 'result-describe', code: 'ResultAccessDenied'}]},
  ]);
});

test('Native public consumer: authorization exercise preserves rejection presence and original cleanup aggregate', async () => {
  const source = await readFile(new URL('./fixtures/release-native-host-authorization.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const original = syntax.body.find(node => node.type === 'FunctionDeclaration' && (node.id as Identifier).name === 'exercise');
  assert(original);
  for (const primary of [undefined, null, false, 0, 'original primitive', new Error('original failure')]) {
    for (const cleanupFailure of [false, true, 2]) {
      const cleanup = cleanupFailure === 2 ? undefined : new Error('original client cleanup'),
        receipts: {computes: number; clientCloseReturned: boolean; serverCloseReturned: boolean; hostCloseReturned: boolean}[] = [],
        closed: string[] = [];
      const host = {handler() {}, async close() {closed.push('host');}};
      const server = {listen(_port: number, _host: string, ready: () => void) {ready();}, address() {return {port: 1234};},
        closeAllConnections() {}, close(done: () => void) {closed.push('server'); done();}};
      const client = {newSubmission() {return {original: true};},
        async startSource() {throw primary;}, async close() {
          closed.push('client'); if (cleanupFailure) throw cleanup;
        }};
      const exercise: (denial: string) => Promise<unknown> = Function('assert', 'receipts', 'root', 'tls', 'join', 'fixtureAuthorization',
        'openInstalledRemoteHttpHost', 'createServer', 'connect', 'userInfo', 'readReadyResult',
        `return (${source.slice(original.start, original.end)});`)(
        assert, receipts, '/owned-fixture', {}, join, () => ({}), async () => host,
        () => server, async () => client, () => ({username: 'fixture-operator'}),
        () => assert.fail('rejected start cannot read a Result'));
      const outcome = await exercise('run-read').then(
        value => ({rejected: false as const, value}), reason => ({rejected: true as const, reason}));
      assert.equal(outcome.rejected, true, 'undefined rejection must not resolve');
      if (cleanupFailure) {
        assert(outcome.reason instanceof AggregateError);
        assert.equal(outcome.reason.errors.length, 2);
        assert.equal(outcome.reason.errors[0], primary);
        assert.equal(outcome.reason.errors[1], cleanup);
      } else assert.equal(outcome.reason, primary);
      assert.deepEqual(closed, ['client', 'server', 'host']);
      assert.equal(receipts[0].computes, 0);
      assert.equal(receipts[0].clientCloseReturned, !cleanupFailure);
      assert.equal(receipts[0].serverCloseReturned, true);
      assert.equal(receipts[0].hostCloseReturned, true);
    }
  }
});

test('Native public consumer: Result readiness polls only the original Result under one finite deadline', async () => {
  const source = await readFile(new URL('./fixtures/release-native-host-authorization.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const helper = syntax.body.find(node => node.type === 'FunctionDeclaration' && (node.id as Identifier).name === 'readReadyResult');
  assert(helper);
  const abort = new Error('fixture deadline');
  type Signal = Pick<AbortSignal, 'throwIfAborted'> & {aborted: boolean};
  type Receipt = {denials?: unknown[]; resultReadAttempts?: number; pendingResultReads?: unknown[]};
  type Execution = {result(name: string): {all(options: {signal: Signal}): unknown}};
  let signal!: Signal, deadlines!: number, sleeps!: number, reads!: number, selected!: number;
  const reset = () => {
    signal = {aborted: false, throwIfAborted() {if (this.aborted) throw abort;}};
    deadlines = 0; sleeps = 0; reads = 0; selected = 0;
  };
  const ready: (execution: Execution, receipt: Receipt) => Promise<unknown> = Function('AbortSignal', 'sleep', `return (${source.slice(helper.start, helper.end)});`)(
    {timeout(ms: number) {assert.equal(ms, 30_000); deadlines++; return signal;}},
    async (ms: number, value: unknown, options: {signal: Signal}) => {
      assert.equal(ms, 100); assert.equal(value, undefined); assert.equal(options.signal, signal); sleeps++;
    });
  const execution = (read: () => unknown): Execution => Object.freeze({result(name: string) {
    assert.equal(name, 'main'); selected++;
    return Object.freeze({all(options: {signal: Signal}) {assert.equal(options.signal, signal); reads++; return read();}});
  }});
  const pending = () => Object.assign(new Error('ResultAccessDenied'), {code: 'ResultAccessDenied', rowsYielded: 0});
  reset();
  const receipt: Receipt = {denials: []}, rows = [{id: 1}, {id: 2}];
  assert.equal(await ready(execution(() => {if (reads < 3) throw pending(); return rows;}), receipt), rows);
  assert.deepEqual({deadlines, sleeps, reads, selected}, {deadlines: 1, sleeps: 2, reads: 3, selected: 1});
  assert.equal(receipt.resultReadAttempts, 3);
  assert.deepEqual(receipt.pendingResultReads, [1, 2].map(attempt =>
    ({attempt, code: 'ResultAccessDenied', rowsYielded: 0})));
  assert.deepEqual(receipt.denials, []);

  for (const error of [Object.assign(pending(), {code: 'ResultUnavailable'}),
    Object.assign(pending(), {rowsYielded: 1}), new Error('unexpected')]) {
    reset();
    await assert.rejects(ready(execution(() => {throw error;}), {}), actual => actual === error);
    assert.deepEqual({reads, sleeps}, {reads: 1, sleeps: 0});
  }
  reset();
  const failure = pending(), exhausted: Receipt = {};
  await assert.rejects(ready(execution(() => {throw failure;}), exhausted), error => error === failure);
  assert.deepEqual({deadlines, sleeps, reads, selected}, {deadlines: 1, sleeps: 299, reads: 300, selected: 1});
  assert.equal(exhausted.resultReadAttempts, 300);
  reset();
  await assert.rejects(ready(execution(() => {signal.aborted = true; throw failure;}), {}), error => error === failure);
  assert.deepEqual({reads, sleeps}, {reads: 1, sleeps: 0});
  reset(); signal.aborted = true;
  await assert.rejects(ready(execution(() => assert.fail('expired deadline cannot read')), {}), error => error === abort);
  assert.deepEqual({reads, sleeps}, {reads: 0, sleeps: 0});
});
