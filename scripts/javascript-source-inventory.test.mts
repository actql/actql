import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFileSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {fileURLToPath} from 'node:url';
import {unexpectedJavaScriptSources} from './javascript-source-inventory.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const executable = 'scripts/javascript-source-inventory.mjs';

function fixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-js-source-check-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const git = (...args: string[]) => {
    const result = spawnSync('git', args, {cwd: root, timeout: 10_000, encoding: 'utf8'});
    assert.equal(result.error, undefined);
    assert.equal(result.status, 0, result.stderr);
  };
  const put = (path: string, bytes: string) => {
    mkdirSync(dirname(join(root, path)), {recursive: true});
    writeFileSync(join(root, path), bytes);
    git('add', '--', path);
  };
  git('init', '-q', '-b', 'main');
  // The emitted check itself is ignored build output, as in this repository.
  put('.gitignore', `/${executable}\n`);
  mkdirSync(join(root, 'scripts'));
  copyFileSync(join(repository, executable), join(root, executable));
  const run = () => spawnSync(process.execPath, [executable], {cwd: root, encoding: 'utf8', timeout: 10_000});
  return {root, git, put, run};
}

test('typed sources, listed JavaScript and untracked output are accepted', t => {
  const f = fixture(t);
  f.put('tools/build.mts', '#!/usr/bin/env node\nexport const typed: number = 1;\n');
  f.put('packages/sdk/json-value-wire.generated.mjs', 'export const generated = 1;\n');
  f.put('scripts/fixtures/external-compute/consumer.mjs', 'export const consumer = 1;\n');
  f.put('docs/example.md', 'The example begins as follows.\n#!/usr/bin/env node\n');
  writeFileSync(join(f.root, 'untracked.mjs'), 'throw Error();\n');
  assert.deepEqual(unexpectedJavaScriptSources(f.root), []);
  const result = f.run();
  assert.equal(result.status, 0, result.stderr);
});

test('other tracked JavaScript is refused by extension or interpreter line', t => {
  const f = fixture(t);
  f.put('tools/manual.mjs', 'export const bytes = 1;\n');
  f.put('examples/retained experiment.cjs', 'module.exports = 1;\n');
  f.put('review/check.JSX', 'export default null;\n');
  f.put('proofs/runner', '#!/usr/bin/env -S node --no-warnings\nconsole.log(1);\n');
  f.put('packages/sdk/json-value-wire.generated.copy.mjs', 'export const copy = 1;\n');
  const expected = ['examples/retained experiment.cjs', 'packages/sdk/json-value-wire.generated.copy.mjs',
    'proofs/runner', 'review/check.JSX', 'tools/manual.mjs'];
  assert.deepEqual(unexpectedJavaScriptSources(f.root), expected);
  const result = f.run();
  assert.equal(result.status, 1, result.stderr);
  for (const path of expected) assert(result.stderr.includes(`Unexpected tracked JavaScript source: ${path}\n`));
});

test('the legacy Node Local host directory is allowed, its neighbors and links are not', t => {
  const f = fixture(t);
  f.put('adapters/host-node/original.test.mjs', 'export const original = 1;\n');
  f.put('adapters/host-node/fixtures/added.cjs', 'module.exports = 1;\n');
  assert.deepEqual(unexpectedJavaScriptSources(f.root), []);
  f.put('adapters/host-node-neighbor/foreign.mjs', 'export const foreign = 1;\n');
  symlinkSync('original.test.mjs', join(f.root, 'adapters/host-node/link.mjs'));
  f.git('add', '--', 'adapters/host-node/link.mjs');
  assert.deepEqual(unexpectedJavaScriptSources(f.root),
    ['adapters/host-node-neighbor/foreign.mjs', 'adapters/host-node/link.mjs']);
});
