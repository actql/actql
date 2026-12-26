import assert from 'node:assert/strict';
import test from 'node:test';
import './github-repository-validation.test.mjs';
import {cleanUpGitHubSourceFixture, githubSourceFixtureClose} from './github-standard-host-cleanup.fixture.mjs';
import {readFileSync} from 'node:fs';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {parse, type Identifier} from 'acorn';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';

type AccountRuntime = {
  executionAuthorizationAdmit(wire: string): unknown;
  executionAuthorizationAccountJson(account: unknown): string;
  executionAuthorizationEvaluate(account: unknown, principal: string, connection: string, resource: string, operation: string): unknown;
  executionAuthorizationEvaluationJson(evaluation: unknown): string;
};

test('GitHub Source fixture retries the same pending Host close after transport closure', async () => {
  for (const failure of [new Error('OriginalHostCleanupPending'), undefined]) {
    let serverCloses = 0, hostCloses = 0;
    const server = {closeAllConnections() {}, close(done: (error?: Error) => void) {serverCloses++; done();}};
    const host = {async close() {if (++hostCloses === 1) throw failure;}};
    const close = githubSourceFixtureClose(server, host);
    let threw = false;
    try {await close();} catch (error) {threw = true; assert.strictEqual(error, failure);}
    assert.equal(threw, true);
    assert.equal(serverCloses, 1); assert.equal(hostCloses, 1);
    await close();
    assert.equal(serverCloses, 1, 'an already closed transport is not a Host cleanup ACK');
    assert.equal(hostCloses, 2, 'the same original Host close still owns its retry');
    await close();
    assert.equal(serverCloses, 1); assert.equal(hostCloses, 2);
  }
});

test('GitHub Source fixture attempts every original closer and preserves failed cleanup evidence', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-github-source-cleanup-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const evidence = join(root, 'original.txt');
  await writeFile(evidence, 'original cleanup evidence');
  const events: string[] = [], first = new Error('OriginalClientCleanupPending');
  const closers = [async () => {events.push('older');},
    async () => {events.push('middle'); throw undefined;},
    async () => {events.push('newer'); throw first;}];
  await assert.rejects(cleanUpGitHubSourceFixture(closers, root), failure => {
    assert(failure instanceof AggregateError);
    assert.deepEqual(failure.errors, [first, undefined]);
    assert.equal(failure.cause, first);
    return true;
  });
  assert.deepEqual(events, ['newer', 'middle', 'older']);
  assert.equal(await readFile(evidence, 'utf8'), 'original cleanup evidence');
});

test('GitHub Source fixture shares its pending original close instead of returning an early ACK', async () => {
  let hostCloses = 0, finish: () => void;
  const host = {close() {hostCloses++; return new Promise<void>(resolve => {finish = resolve;});}};
  const server = {closeAllConnections() {}, close(done: (error?: Error) => void) {done();}};
  const close = githubSourceFixtureClose(server, host);
  const first = close(), second = close();
  assert.strictEqual(second, first);
  let settled = false;
  second.then(() => {settled = true;});
  for (let index = 0; index < 4; index++) await Promise.resolve();
  assert.equal(hostCloses, 1); assert.equal(settled, false);
  finish!();
  await first;
  assert.equal(settled, true);
});


// Exact positive fixture Account, interpreted only by its original Core. The
// provider read grant does not imply the independent Host Run-creation grant.
test('GitHub Source Host fixture keeps finite Run admission separate from provider and result rights', async () => {
  const common = await import(new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url).href) as AccountRuntime;
  const source = readFileSync(new URL('./github-standard-host.integration.test.mjs', import.meta.url), 'utf8');
  const tree = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const names = new Set(['hostReadEntry', 'hostRunEntry', 'sourceHostAuthorization']);
  const declarations = tree.body.flatMap(node => node.type === 'VariableDeclaration'
    ? node.declarations.filter(value => names.has((value.id as Identifier).name)) : []);
  assert(declarations.some(value => (value.id as Identifier).name === 'hostReadEntry'));
  assert(declarations.some(value => (value.id as Identifier).name === 'sourceHostAuthorization'));
  const wire = new Function('canonicalJson', declarations.map(value =>
    'const ' + source.slice(value.start, value.end) + ';').join('\n') +
    '\nreturn sourceHostAuthorization.accountConfiguration;')(canonicalJson);
  const account = common.executionAuthorizationAdmit(wire);
  assert.equal(JSON.parse(common.executionAuthorizationAccountJson(account)).state, 'admitted');
  const evaluate = (original: unknown, resource: string, operation: string, connection = 'actql-remote-host') =>
    JSON.parse(common.executionAuthorizationEvaluationJson(common.executionAuthorizationEvaluate(
      original, 'source-reader', connection, resource, operation)));
  for (const resource of ['installed-multi-acquired', 'row-source-acquired']) {
    assert.deepEqual(evaluate(account, resource, 'write'),
      {outcome: 'allow', entry_id: 'host-run-acceptance'});
  }
  for (const resource of ['result/audit', 'result/consumed', 'result/consumed_a',
    'result/consumed_b', 'result/grouped', 'result/issues', 'result/joined', 'result/windowed', 'run']) {
    assert.deepEqual(evaluate(account, resource, 'read'),
      {outcome: 'allow', entry_id: 'host-original-observations'});
  }
  for (const [resource, operation, connection] of [
    ['source-free-values', 'write', 'actql-remote-host'],
    ['row-source-acquired', 'write', 'another-host'],
    ['result/not-declared', 'read', 'actql-remote-host'],
    ['issues', 'read', 'actql-remote-host'],
    ['run', 'write', 'actql-remote-host'],
  ]) assert.deepEqual(evaluate(account, resource, operation, connection),
    {outcome: 'deny', reason: 'no_match'});
  const document = JSON.parse(wire) as {entries: {entry_id: string}[]};
  assert.deepEqual(document.entries.map(value => value.entry_id),
    ['host-original-observations', 'host-run-acceptance']);
  const readOnly = common.executionAuthorizationAdmit(canonicalJson({...document,
    entries: document.entries.filter(value => value.entry_id !== 'host-run-acceptance')}));
  assert.deepEqual(evaluate(readOnly, 'row-source-acquired', 'write'),
    {outcome: 'deny', reason: 'no_match'});
  assert.equal(evaluate(readOnly, 'run', 'read').outcome, 'allow');
});
