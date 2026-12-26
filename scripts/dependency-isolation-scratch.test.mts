// Exercise scratch ownership through the Common dependency isolation entrypoint.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync,
  readdirSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';

const script = 'check-core-without-connectors.mjs';

type FixtureMode = 'passed' | 'failed' | 'preserve' | 'spawn-failed';

function fixture(t: TestContext, mode: FixtureMode = 'passed') {
  const root = mkdtempSync(join(tmpdir(), 'actql-isolation-lifecycle-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const checkout = join(root, 'checkout');
  const scratch = join(root, 'scratch');
  const bin = join(root, 'bin');
  for (const directory of [join(checkout, 'scripts'), scratch, bin]) {
    mkdirSync(directory, {recursive: true});
  }
  for (const name of [script, 'owned-scratch.mjs']) {
    copyFileSync(new URL(name, import.meta.url), join(checkout, 'scripts', name));
  }
  writeFileSync(join(checkout, 'package.json'), '{"type":"module"}');
  writeFileSync(join(checkout, 'scripts/portable-core.mjs'), `
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
export function copyProductionCore(root, isolated) {
  writeFileSync(join(isolated, 'diagnostic'), 'core evidence');
  return {roots: [], packages: []};
}`);
  const moon = join(bin, 'moon');
  writeFileSync(moon, `#!${process.execPath}
${mode === 'failed' ? "console.error('original isolation child failure'); process.exit(7);" : ''}
`);
  chmodSync(moon, 0o755);
  if (mode === 'spawn-failed') rmSync(moon);
  const env: NodeJS.ProcessEnv = {...process.env, PATH: bin, TMPDIR: scratch,
    ACTQL_TEST_PRESERVE_SCRATCH: mode === 'preserve' ? '1' : ''};
  const result = spawnSync(process.execPath, [join(checkout, 'scripts', script)], {
    encoding: 'utf8', env,
  });
  return {...result, scratch};
}

test(`${script}: success removes its new scratch`, t => {
  const result = fixture(t);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(readdirSync(result.scratch), []);
  assert.match(result.stdout, /removed .*actql-common-closure-/u);
});

test(`${script}: failure keeps the original failure and diagnostic path`, t => {
  const result = fixture(t, 'failed');
  assert.equal(result.status, 7);
  assert.match(result.stderr, /original isolation child failure/u);
  const path = /scratch kept: (.*)/u.exec(result.stderr)?.[1];
  assert.ok(path, result.stderr);
  assert.ok(existsSync(join(path, 'diagnostic')));
  assert.doesNotMatch(result.stderr, /cleanup failed/u);
});

test(`${script}: explicit preservation retains successful evidence`, t => {
  const result = fixture(t, 'preserve');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stderr, /preservation requested; scratch kept:/u);
  assert.equal(readdirSync(result.scratch).length, 1);
});

test('core isolation retains its new tree when moon cannot spawn', t => {
  const result = fixture(t, 'spawn-failed');
  assert.equal(result.status, 1);
  assert.match(result.stderr, /spawnSync moon ENOENT/u);
  const path = /scratch kept: (.*)/u.exec(result.stderr)?.[1];
  assert.ok(path, result.stderr);
  assert.equal(readFileSync(join(path, 'diagnostic'), 'utf8'), 'core evidence');
});
