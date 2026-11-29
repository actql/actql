import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import test from 'node:test';
import {fileURLToPath} from 'node:url';

// Async hook failures can escape ordinary Promise rejection handling. Keep the
// actual Node hook boundary in a fresh process, not in the test supervisor.
test('native short queries retain one operation when async context starts after query creation', () => {
  const probe = fileURLToPath(new URL('./fixtures/source-query-async-context-probe.mjs', import.meta.url));
  const child = spawnSync(process.execPath, [probe],
    {encoding: 'utf8', timeout: 15000, env: {...process.env, NODE_OPTIONS: ''}});
  assert.ifError(child.error);
  assert.equal(child.signal, null, child.stderr);
  assert.equal(child.status, 0, child.stderr);
  assert.equal(child.stdout.trim(), 'original-query-context-complete');
});
