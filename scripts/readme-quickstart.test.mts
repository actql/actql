import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {readmeQuickstart} from './readme-quickstart.mjs';
import {finiteValuesOperatorAccount} from './test-native-local-source-result.mjs';
import {parse, type AwaitExpression, type CallExpression, type Identifier} from 'acorn';

const markdown = await readFile(new URL('../docs/development.md', import.meta.url), 'utf8');
test('README has one executable Program, Client, expected output and command set', () => {
  const value = readmeQuickstart(markdown);
  assert.match(value.program, /id: customer.open_orders/u);
  assert.match(value.client, /from '@actql\/node'/u);
  assert.match(value.client, /client\.newSubmission\(\{nonce: 'customer-open-orders'\}\)/u);
  assert.match(value.client, /format: 'yaml', submissionRef/u);
  assert.match(value.client, /writeFile\('submission\.json'/u);
  assert.doesNotMatch(value.client, /requestId:/u);
  assert.equal(value.install, 'npm init -y >/dev/null\n' +
    'npm install --ignore-scripts --no-save "$ACTQL_PACKED_CLIENT_PACKAGES"/*.tgz');
  assert.deepEqual(value.expected.trimEnd().split('\n').map(JSON.parse as (line: string) => unknown),
    [{customer_id: 'c1', order_count: 1, total_amount: 120},
      {customer_id: 'c2', order_count: 1, total_amount: 80}]);
});
test('ambiguous examples and command drift fail instead of skipping acceptance', () => {
  assert.throws(() => readmeQuickstart(markdown.replace('### Run a query',
    '```yaml\nother: example\n```\n### Run a query')), /AmbiguousQuickstart/u);
  assert.throws(() => readmeQuickstart(markdown.replace('node quickstart.mjs',
    'node different.mjs')), /ChangedQuickstartCommands/u);
});

test('README HTTPS operator selects only current principal reads and the original pure request target', async () => {
  const source = await readFile(new URL('./fixtures/packed-readme-quickstart.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations = syntax.body.filter(node => node.type === 'VariableDeclaration')
    .flatMap(node => node.declarations);
  const directory = 'readme-http-state';
  const account = finiteValuesOperatorAccount();
  assert.equal(account.version, 'actql-execution-account-config/0.1');
  assert.equal(account.account_id, 'operator');
  assert.deepEqual(account.entries.map(entry => [entry.entry_id, entry.resource.any_of, entry.operation.any_of]), [
    ['compute-write', ['source-free-values'], ['write']],
    ['publish', ['run'], ['publish', 'submit']],
    ['result-main-read', ['result/main'], ['read']],
    ['run-read', ['run'], ['read']],
  ]);
  for (const entry of account.entries) {
    assert.equal(entry.outcome, 'allow');
    assert.deepEqual(entry.principal, {any_of: ['operator']});
    assert.deepEqual(entry.connection, {any_of: ['cli']});
    assert.deepEqual(entry.exclusions, []);
  }
  const bytes = Buffer.from(JSON.stringify(account));
  const original = declarations.find(node => (node.id as Identifier).name === 'account')?.init;
  assert(original?.type === 'AwaitExpression');
  const read = original.argument;
  const readAccount = Function('readFile', 'join', 'directory', `return (${source.slice(read.start, read.end)});`);
  assert.equal(readAccount((path: string) => {
    assert.equal(path, join(directory, 'source', 'account.json'));
    return bytes;
  }, join, directory), bytes);
  const host = (declarations.find(node => (node.id as Identifier).name === 'host')!.init as AwaitExpression).argument as CallExpression;
  assert.equal((host.callee as Identifier).name, 'openInstalledRemoteHttpHost');
  const options = host.arguments[0];
  const selected = Function('directory', 'account', `return (${source.slice(options.start, options.end)});`)(directory, bytes);
  assert.equal(selected.directory, directory);
  assert.equal(selected.authorization.principal, 'operator');
  assert.equal(selected.authorization.connection, 'cli');
  assert.equal(selected.authorization.realization, 'source-free-values');
  assert.equal(selected.authorization.currentAccount('operator'), bytes);
  assert.equal(selected.authorization.currentAccount('other'), undefined);
});
