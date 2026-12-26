import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, relative} from 'node:path';
import {fileURLToPath} from 'node:url';
import test, {type TestContext} from 'node:test';
import {linkedMoonJsSource} from './build-sdk-package.mjs';
import {stagePreparedMoonDependencies} from './fixtures/prepared-moon-dependencies.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';

const sourceRoot = new URL('../adapters/host-common/', import.meta.url);
test('a thrown physical commit cannot become a known unsent failure', t => {
  const scratch = mkdtempSync(join(tmpdir(), 'actql-if-sqlite-mutation-'));
  try {
    const source = join(scratch, 'src/platform_node/sqlite_scope');
    const adapter = join(scratch, 'adapters/host-common');
    mkdirSync(source, {recursive: true});
    mkdirSync(adapter, {recursive: true});
    const packageRoot = new URL('../src/platform_node/sqlite_scope/', import.meta.url);
    for (const name of ['moon.pkg', 'transaction.mbt', 'transaction_js.mbt', 'local_scope.mbt']) {
      cpSync(new URL(name, packageRoot), join(source, name));
    }
    for (const name of ['capacity_arithmetic', 'host_observation', 'sha256', 'sqlite_journal_batch', 'platform_node/unkeyed_crypto']) {
      cpSync(new URL(`../src/${name}/`, import.meta.url), join(scratch, 'src', name), {recursive: true});
    }
    cpSync(new URL('../moon.mod', import.meta.url), join(scratch, 'moon.mod'));
    const repository = fileURLToPath(new URL('../', import.meta.url));
    const dependencies = stagePreparedMoonDependencies(repository, scratch);
    const members = ['.', ...dependencies.map(({root}) => relative(scratch, root))];
    writeFileSync(join(scratch, 'moon.work'), `members = ${JSON.stringify(members)}\n`);
    const transaction = join(source, 'transaction.mbt');
    const body = readFileSync(transaction, 'utf8');
    const knownBodyFailure = '!committing && inactive && !sqlite_has_cause(rollback_cause)';
    assert.equal(body.split(knownBodyFailure).length, 2, 'Select the original transaction outcome decision');
    writeFileSync(transaction, body.replace(knownBodyFailure, 'inactive && !sqlite_has_cause(rollback_cause)'));
    const moon = process.env.MOON_HOME === undefined ? 'moon' : join(process.env.MOON_HOME, 'bin/moon');
    const linked = spawnSync(moon, ['build', '--target', 'js', '--release', '--frozen', '-j', '2',
      '--output-json', 'src/platform_node/sqlite_scope'], {cwd: scratch, encoding: 'utf8', timeout: 30_000});
    assert.equal(linked.error, undefined);
    assert.equal(linked.status, 0, linked.stdout + linked.stderr);
    const owner = 'platform_node/sqlite_scope';
    stageNodeRuntime(owner, linkedMoonJsSource(linked.stdout, owner), scratch);
    for (const name of ['sqlite-transaction.mjs', 'sqlite-transaction.test.mjs']) {
      cpSync(new URL(name, sourceRoot), join(adapter, name));
    }
    assertMutationFailure(t, adapter, 'sqlite-transaction.test.mjs',
      '^lost physical COMMIT reply retains Unknown', /OriginalJournalCommitOutcomeUnknown/u);
  } finally { rmSync(scratch, {recursive: true, force: true}); }
});

function assertMutationFailure(
  t: TestContext,
  directory: string, testFile: string, selected: string, diagnostic: RegExp,
) {
  const env = {...process.env}; delete env.NODE_TEST_CONTEXT;
  const child = spawnSync(process.execPath, ['--test', '--test-reporter=tap',
    `--test-name-pattern=${selected}`, testFile],
  {cwd: directory, env, encoding: 'utf8', timeout: 10000, maxBuffer: 1024 * 1024});
  assert.equal(child.error, undefined);
  assert.equal(child.signal, null);
  assert.equal(child.status, 1, child.stdout + child.stderr);
  const output = child.stdout + child.stderr;
  assert.match(output, diagnostic);
  assert.match(output, /# fail 1/u);
  assert.doesNotMatch(output, /ERR_MODULE_NOT_FOUND|SyntaxError|test timed out/u);
  t.diagnostic(output);
}

const mutations = [
  {
    name: 'an observation wrapper cannot replace the original operation failure with success',
    module: 'observation.mjs',
    test: 'observation.test.mjs',
    dependencies: ['ledger-contract.generated.mjs'],
    selected: '^queue overflow and delivery failure cannot replace an operation result',
    before: '        throw cause;',
    after: '        return undefined;',
    diagnostic: /Missing expected rejection/u,
  },
];
for (const mutation of mutations) {
  test(mutation.name, t => {
    const scratch = mkdtempSync(join(tmpdir(), 'actql-if-owner-mutation-'));
    try {
      mkdirSync(join(scratch, 'node_modules/@actql'), {recursive: true});
      symlinkSync(new URL('../packages/client-wire/', import.meta.url),
        join(scratch, 'node_modules/@actql/client-wire'), 'dir');
      const source = readFileSync(new URL(mutation.module, sourceRoot), 'utf8');
      assert.equal(source.split(mutation.before).length, 2, 'Select the exact existing Owner fence');
      writeFileSync(join(scratch, mutation.module), source.replace(mutation.before, mutation.after));
      writeFileSync(join(scratch, mutation.test), readFileSync(new URL(mutation.test, sourceRoot)));
      for (const name of mutation.dependencies ?? []) {
        writeFileSync(join(scratch, name), readFileSync(new URL(name, sourceRoot)));
      }
      assertMutationFailure(t, scratch, mutation.test, mutation.selected, mutation.diagnostic);
    } finally { rmSync(scratch, {recursive: true, force: true}); }
  });
}
