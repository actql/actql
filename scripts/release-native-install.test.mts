// Own-process mechanism and inert selection tests, not Native/Host runtime or
// public installation. Full genuine supplier/Remote acceptance stays separate.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {parse, type AwaitExpression, type CallExpression, type Identifier, type Literal,
  type MemberExpression, type ObjectExpression, type Property} from 'acorn';
import {nativeCliReleaseInstallSelection, nativeReleaseInstallSelection, nativeStandaloneEnvironment, readInstalledPythonSdkPair, requireCrossClientManifest} from './release-native-install.mjs';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {writeInertSdkCandidate} from './fixtures/release-python-wheels.mjs';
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

async function remoteFixture() {
  const source = await readFile(new URL('./fixtures/release-native-host.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations = syntax.body.filter(node => node.type === 'VariableDeclaration')
    .flatMap(node => node.declarations);
  return {source, syntax, declarations};
}

function calls(node: unknown): CallExpression[] {
  if (node === null || typeof node !== 'object') return [];
  return [...((node as {type?: string}).type === 'CallExpression' ? [node as CallExpression] : []),
    ...Object.values(node).filter(value => value !== null && typeof value === 'object')
      .flatMap(value => Array.isArray(value) ? value.flatMap(calls) : calls(value))];
}

test('Native public consumer: Remote operator grants only current-principal pure submission and separate Run/main reads', async () => {
  const {source, declarations} = await remoteFixture();
  const original = declarations.find(node => (node.id as Identifier).name === 'authorization');
  assert(original);
  const authorization = Function('userInfo', `return (${source.slice(original.init!.start, original.init!.end)});`)(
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
  const host = (declarations.find(node => (node.id as Identifier).name === 'host')!.init as AwaitExpression).argument as CallExpression;
  assert.equal((host.callee as Identifier).name, 'openInstalledRemoteHttpHost');
  const selected = (host.arguments[0] as ObjectExpression).properties.filter(node => ((node as Property).key as Identifier).name === 'authorization');
  assert.equal(selected.length, 1); assert.equal(((selected[0] as Property).value as Identifier).name, 'authorization');
});

test('Native public consumer: installed denial controls remove only the selected independent read permission', async () => {
  const {source, declarations} = await remoteFixture();
  const original = declarations.find(node => (node.id as Identifier).name === 'authorization');
  const principal = () => ({username: 'native-release-operator'});
  const positive = Function('userInfo', `return (${source.slice(original!.init!.start, original!.init!.end)});`)(principal);
  const negative = await readFile(new URL('./fixtures/release-native-host-authorization.mjs', import.meta.url), 'utf8');
  const syntax = parse(negative, {sourceType: 'module', ecmaVersion: 'latest'});
  const factory = syntax.body.find(node => node.type === 'FunctionDeclaration' && (node.id as Identifier).name === 'fixtureAuthorization');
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
