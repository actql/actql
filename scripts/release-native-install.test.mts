// Own-process mechanism and inert selection tests, not Native/Host runtime or
// public installation. Full genuine supplier/Remote acceptance stays separate.
import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readFile, realpath, rm, symlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {parse, type CallExpression, type Literal, type Node, type Property} from 'acorn';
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
    assert.throws(() => Reflect.apply(nativeCliReleaseInstallSelection, undefined, [input]));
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
  assert(actual.close);
  assert.equal(actual.close.aliveAfterClose, true); assert.equal(actual.close.scopedStateFd0, true);
  assert.equal(actual.closeObservationAcknowledged, true);
  await assert.rejects(runNativeInstallCommand(process.execPath, ['-e', script, join(state, 'held'), 'held'], options),
    failure => {
      const {commandRecord} = failure as {commandRecord: typeof actual};
      return commandRecord.closeObservationFailure && commandRecord.code === 2;
    });
  const missing = await runNativeInstallCommand(join(root, 'no-binary'), [], {cwd: root, env: {PATH: ''}, expectedError: 'ENOENT'});
  assert.equal(missing.spawnFailure, 'ENOENT');
});

async function remoteFixture() {
  const source = await readFile(new URL('./fixtures/release-native-host.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations = syntax.body.filter(node => node.type === 'VariableDeclaration')
    .flatMap(node => node.declarations);
  return {source, syntax, declarations};
}

function calls(node: unknown): CallExpression[] {
  if (node === null || typeof node !== 'object') return [];
  return [...('type' in node && node.type === 'CallExpression' ? [node as CallExpression] : []),
    ...Object.values(node).filter(value => value !== null && typeof value === 'object')
      .flatMap(value => Array.isArray(value) ? value.flatMap(calls) : calls(value))];
}

function named(node: Node | null | undefined, name: string) {
  return node?.type === 'Identifier' && 'name' in node && node.name === name;
}
function literalValue(node: Node | undefined): Literal['value'] | undefined {
  return node?.type === 'Literal' ? (node as Literal).value : undefined;
}

test('Native Remote fixture keeps even an undefined or null first rejection until the sibling settles', async () => {
  const {source, syntax} = await remoteFixture();
  const helper = syntax.body.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'parallel');
  assert(helper);
  const parallel: (work: readonly (() => Promise<unknown>)[]) => Promise<unknown[]> = Function('assert', `return (${source.slice(helper.start, helper.end)});`)(assert);
  assert.deepEqual(await parallel([async () => 7, async () => 9]), [7, 9]);
  for (const first of [undefined, null, new Error('original failure')]) {
    const sibling = Promise.withResolvers(), later = new Error('later failure');
    let settled = false;
    const reply = parallel([async () => {throw first;}, () => sibling.promise]).then(
      value => {settled = true; return {rejected: false, value};},
      reason => {settled = true; return {rejected: true, reason};});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(settled, false, 'Keep the original sibling alive until its own terminal');
    sibling.reject(later);
    assert.deepEqual(await reply, {rejected: true, reason: first});
  }
});

test('Native public consumer: Remote operator grants only current-principal pure submission and separate Run/main reads', async () => {
  const {source, declarations} = await remoteFixture();
  const original = declarations.find(node => named(node.id, 'authorization'));
  assert(original);
  assert(original.init);
  const authorization: {accountConfiguration: string} = Function('userInfo', `return (${source.slice(original.init.start, original.init.end)});`)(
    () => ({username: 'native-release-operator'}));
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
  const initializer = declarations.find(node => named(node.id, 'host'))?.init;
  assert(initializer?.type === 'AwaitExpression' && initializer.argument.type === 'CallExpression');
  const host = initializer.argument;
  assert(named(host.callee, 'openInstalledRemoteHttpHost'));
  const [settings] = host.arguments;
  assert(settings.type === 'ObjectExpression');
  const selected = settings.properties.filter((node): node is Property =>
    node.type === 'Property' && named(node.key, 'authorization'));
  assert.equal(selected.length, 1); assert(named(selected[0].value, 'authorization'));
});

test('Native public consumer: installed denial controls remove only the selected independent read permission', async () => {
  const {source, declarations} = await remoteFixture();
  const original = declarations.find(node => named(node.id, 'authorization'));
  assert(original?.init);
  const principal = () => ({username: 'native-release-operator'});
  const positive: {accountConfiguration: string} = Function('userInfo', `return (${source.slice(original.init.start, original.init.end)});`)(principal);
  const negative = await readFile(new URL('./fixtures/release-native-host-authorization.mjs', import.meta.url), 'utf8');
  const syntax = parse(negative, {sourceType: 'module', ecmaVersion: 'latest'});
  const factory = syntax.body.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'fixtureAuthorization');
  assert(factory);
  const authorization = Function('userInfo', `return (${negative.slice(factory.start, factory.end)});`)(principal);
  assert.deepEqual(authorization(), positive);
  for (const omitted of ['run-read', 'result-main-read']) {
    const expected: {entries: {entry_id: string}[]} = JSON.parse(positive.accountConfiguration);
    expected.entries = expected.entries.filter(entry => entry.entry_id !== omitted);
    assert.deepEqual(JSON.parse(authorization(omitted).accountConfiguration), expected);
  }
});

test('Native public consumer: authorization exercise preserves rejection presence and original cleanup aggregate', async () => {
  const source = await readFile(new URL('./fixtures/release-native-host-authorization.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const original = syntax.body.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'exercise');
  assert(original);
  for (const primary of [undefined, null, false, 0, 'original primitive', new Error('original failure')]) {
    for (const cleanupFailure of [false, true, 2]) {
      const cleanup = cleanupFailure === 2 ? undefined : new Error('original client cleanup');
      const receipts: {computes: number; clientCloseReturned: boolean; serverCloseReturned: boolean; hostCloseReturned: boolean}[] = [];
      const closed: string[] = [];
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
        value => ({rejected: false, value}), reason => ({rejected: true, reason}));
      assert.equal(outcome.rejected, true, 'undefined rejection must not resolve');
      assert('reason' in outcome);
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
  const helper = syntax.body.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'readReadyResult');
  assert(helper);
  const abort = new Error('fixture deadline');
  type Signal = Pick<AbortSignal, 'aborted' | 'throwIfAborted'> & {aborted: boolean};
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

test('Native public consumer: implicit SQL Result uses main in the original Remote commands and SDK schema read', async () => {
  const {source, syntax} = await remoteFixture();
  const query = calls(syntax).filter(node => named(node.callee, 'writeFile') && literalValue(node.arguments[0]) === 'query.sql');
  assert.equal(query.length, 1);
  assert.equal(literalValue(query[0].arguments[1]), 'SELECT 1 AS id UNION ALL SELECT 2 AS id ORDER BY id');
  // docs/reference/syntax.md specifies main when a read-only Program has no
  // RESULT. Independently require all three original selectors to use it.
  const original = syntax.body.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'singleClientCase');
  assert(original);
  const allCalls = calls(original);
  const cli = allCalls.filter(node => named(node.callee, 'run') &&
    node.arguments.some(argument => literalValue(argument) === '--result-name'));
  assert.deepEqual(cli.map(node => literalValue(node.arguments[0])), ['read', 'delivery-attempt']);
  const sdk = allCalls.filter(node => node.callee.type === 'MemberExpression' &&
    named(node.callee.object, 'execution') && named(node.callee.property, 'result'));
  assert.equal(sdk.length, 1);
  const selectors = [...cli.map(node => node.arguments[
    node.arguments.findIndex(argument => literalValue(argument) === '--result-name') + 1]), sdk[0].arguments[0]];
  for (const selector of selectors) {
    assert.equal(selector.type, 'Literal'); assert.equal(literalValue(selector), 'main');
  }

});
