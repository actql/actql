import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import test from 'node:test';
import {parse} from 'acorn';
import type {AnyNode, CallExpression, VariableDeclarator} from 'acorn';

function nodes(ast: AnyNode): AnyNode[] {
  const found: AnyNode[] = [];
  function visit(value: unknown) {
    if (!value || typeof value !== 'object') return;
    if ('type' in value && typeof value.type === 'string') found.push(value as AnyNode);
    for (const child of Object.values(value)) {
      if (Array.isArray(child)) child.forEach(visit);
      else if (child && typeof child === 'object') visit(child);
    }
  }
  visit(ast);
  return found;
}

function namedDeclarations(ast: AnyNode[], name: string) {
  return ast.filter((node): node is VariableDeclarator => node.type === 'VariableDeclarator' &&
    node.id.type === 'Identifier' && node.id.name === name);
}

function installedOptions(declaration: VariableDeclarator) {
  const initializer = declaration.init;
  assert.ok(initializer?.type === 'AwaitExpression' && initializer.argument.type === 'CallExpression');
  const options = initializer.argument.arguments[0];
  assert.ok(options);
  return options;
}

function writesTo(writes: CallExpression[], filename: string) {
  return writes.filter(node => {
    const path = node.arguments[0];
    const name = path?.type === 'CallExpression' ? path.arguments[1] : undefined;
    return name?.type === 'Literal' && name.value === filename;
  });
}

test('both packed Remote Hosts install only the authored request and observation tuples', () => {
  const source = readFileSync(new URL('./test-node-client-package.mjs', import.meta.url), 'utf8');
  const parseSource = (text: string) => parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const ast = nodes(parseSource(source));
  const policy = namedDeclarations(ast, 'remoteAuthorization');
  assert.equal(policy.length, 1, 'The operator must explicitly install the Remote Account');
  const principal = 'packed-operator';
  const initializer = policy[0].init;
  assert.ok(initializer);
  const authorization = compileFunction('return ' + source.slice(initializer.start, initializer.end),
    ['userInfo'])(() => ({username: principal}));
  const account = JSON.parse(authorization.accountConfiguration);
  assert.equal(account.version, 'actql-execution-account-config/0.1');
  assert.equal(account.account_id, 'packed-remote-account');
  const rowSource = readFileSync(new URL('../adapters/host-node/installed-duckdb-source.mjs', import.meta.url), 'utf8');
  assert.match(rowSource, /realizationKey: 'duckdb-acquired'/u);
  const tuples = [];
  for (const entry of account.entries) {
    assert.equal(entry.outcome, 'allow');
    assert.deepEqual(entry.principal, {any_of: [principal]});
    assert.deepEqual(entry.connection, {any_of: ['actql-remote-host']});
    assert.deepEqual(entry.exclusions, []);
    assert.deepEqual(Object.keys(entry.resource), ['any_of']);
    assert.deepEqual(Object.keys(entry.operation), ['any_of']);
    assert.deepEqual(entry.resource.any_of, [...entry.resource.any_of].sort());
    assert.deepEqual(entry.operation.any_of, [...entry.operation.any_of].sort());
    for (const resource of entry.resource.any_of) for (const operation of entry.operation.any_of) {
      tuples.push(resource + ':' + operation);
    }
  }
  assert.deepEqual(tuples.sort(), ['result/answer:read', 'result/b:read', 'result/c:read',
    'result/last:read', 'run:read', 'duckdb-acquired:write', 'source-free-values:write'].sort());
  const primary = namedDeclarations(ast, 'remoteHost');
  assert.equal(primary.length, 1);
  const first = installedOptions(primary[0]);
  const firstOptions = compileFunction('return ' + source.slice(first.start, first.end),
    ['join', 'root', 'sourceProfilePath', 'hostCapacityPolicy', 'userInfo', 'heldDispatch', 'remoteAuthorization'])(
    (...parts: string[]) => parts.join('/'), 'root', 'source-profile', {}, () => ({username: principal}), undefined, authorization);
  assert.equal(firstOptions.authorization, authorization);
  assert.equal(firstOptions.authenticate('Bearer packed-test-token'), principal);
  assert.equal(firstOptions.authenticate('Bearer foreign'), undefined);
  const writes = ast.filter((node): node is CallExpression => node.type === 'CallExpression' &&
    node.callee.type === 'Identifier' && node.callee.name === 'writeFile');
  const sidecar = writesTo(writes, 'remote-authorization.json');
  assert.equal(sidecar.length, 1);
  assert.equal(source.slice(sidecar[0].arguments[1].start, sidecar[0].arguments[1].end),
    'JSON.stringify(remoteAuthorization)');
  const restart = writesTo(writes, 'restart-remote-host.mjs');
  assert.equal(restart.length, 1);
  const template = restart[0].arguments[1];
  assert.ok(template?.type === 'TemplateLiteral');
  assert.equal(template.expressions.length, 0);
  const child = template.quasis[0].value.cooked;
  assert.equal(typeof child, 'string');
  assert.ok(child !== null && child !== undefined);
  const [host] = namedDeclarations(nodes(parseSource(child)), 'host');
  assert.ok(host);
  const options = installedOptions(host);
  const restored = compileFunction('return ' + child.slice(options.start, options.end),
    ['join', 'process', 'hostCapacityPolicy', 'readFileSync', 'userInfo'])(
    (...parts: string[]) => parts.join('/'), {cwd: () => 'fresh-restart', env: {}}, {},
    (path: string, encoding: string) => {assert.equal(path, 'remote-authorization.json'); assert.equal(encoding, 'utf8');
      return JSON.stringify(authorization);}, () => ({username: principal}));
  assert.deepEqual(restored.authorization, authorization);
  assert.equal(restored.authenticate('Bearer packed-test-token'), principal);
  assert.equal(restored.authenticate('Bearer foreign'), undefined);
});

test('the repeated-cancel caller distinguishes the attempt from its original Run cancellation', async () => {
  const source = readFileSync(new URL('./test-node-client-package.mjs', import.meta.url), 'utf8');
  const start = source.indexOf('const repeatedCancellation = await cancelledRun.cancel();');
  assert.ok(start >= 0);
  const end = source.indexOf("assert.equal((await cancelledRun.wait()).status, 'cancelled');", start);
  assert.ok(end > start);
  const original = Object.freeze({fixture: 'same-cancelled-run'});
  const consume = compileFunction('return (async () => {' + source.slice(start, end) + '})();',
    ['assert', 'cancelledRun']);
  let calls = 0;
  const response = {kind: 'already_satisfied', cancellation: {kind: 'already_requested', ref: original}};
  await consume(assert, {ref: original, async cancel() {calls++; return response;}});
  assert.equal(calls, 1);
  for (const changed of [{...response, kind: 'accepted'},
    {...response, cancellation: {...response.cancellation, kind: 'already_terminal'}},
    {...response, cancellation: {...response.cancellation, ref: {fixture: 'foreign'}}}]) {
    await assert.rejects(consume(assert, {ref: original, cancel: async () => changed}),
      {code: 'ERR_ASSERTION'});
  }
});
