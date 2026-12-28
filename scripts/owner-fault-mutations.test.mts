import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, relative} from 'node:path';
import {fileURLToPath} from 'node:url';
import test, {type TestContext} from 'node:test';
import {stagePreparedMoonDependencies} from './fixtures/prepared-moon-dependencies.mjs';

const sourceRoot = new URL('../adapters/host-common/', import.meta.url);
test('an unconfirmed Journal COMMIT cannot become an ordinary observation conflict', t => {
  const scratch = mkdtempSync(join(tmpdir(), 'actql-if-journal-mutation-'));
  try {
    const repository = fileURLToPath(new URL('../', import.meta.url));
    cpSync(join(repository, 'src'), join(scratch, 'src'), {recursive: true, verbatimSymlinks: true});
    cpSync(join(repository, 'moon.mod'), join(scratch, 'moon.mod'));
    const dependencies = stagePreparedMoonDependencies(repository, scratch);
    const members = ['.', ...dependencies.map(({root}) => relative(scratch, root))];
    writeFileSync(join(scratch, 'moon.work'), `members = ${JSON.stringify(members)}\n`);

    const owner = 'src/run_publication_host';
    const transaction = join(scratch, owner, 'client_status_operation.mbt');
    const source = readFileSync(transaction, 'utf8');
    const original = 'OutcomeUnknown(attempt, cause) => {\n      let unknown = StatusCommitUnknown(cause)';
    assert.equal(source.split(original).length, 2, 'Select the original uncertain COMMIT reply');
    writeFileSync(transaction, source.replace(original,
      'OutcomeUnknown(attempt, _) => {\n      let unknown = StatusObservationChanged'));

    const moon = process.env.MOON_HOME === undefined ? 'moon' : join(process.env.MOON_HOME, 'bin/moon');
    const selected = 'status resolves a lost COMMIT reply only after the original attempt and Read return are confirmed';
    const result = spawnSync(moon, ['test', '--target', 'js', '--frozen', '-j', '2',
      `${owner}/client_status_operation_wbtest.mbt`, '--filter', selected],
    {cwd: scratch, encoding: 'utf8', timeout: 120_000});
    assert.equal(result.error, undefined);
    assert.equal(result.signal, null);
    const output = result.stdout + result.stderr;
    assert.equal(result.status, 2, output);
    assert.ok(output.includes(selected), output);
    assert.match(output, /client_status_operation_wbtest\.mbt:\d+:\d+[^\n]* FAILED:/u);
    assert.match(output, /Total tests: 1, passed: 0, failed: 1/u);
    t.diagnostic(output);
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
