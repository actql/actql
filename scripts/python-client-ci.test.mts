import assert from 'node:assert/strict';
import {readdirSync} from 'node:fs';
import test from 'node:test';
import {pythonClientSteps, remotePythonClientTests} from './check-python-client.mjs';

test('reviewed Python SDK callers reach the original nonzero runner once each', () => {
  const candidates = readdirSync(new URL('../packages/python-sdk/tests/', import.meta.url))
    .filter(name => /^test_.*\.py$/u.test(name) && !/^test_(?:local|release)_/u.test(name)).sort();
  assert.deepEqual([...remotePythonClientTests].sort(), candidates,
    'New callers need an explicit dependency/profile review before joining this selection');
  const steps = pythonClientSteps('selected-python', {remoteOnly: true}).slice(1);
  assert.equal(steps.length, remotePythonClientTests.length);
  assert.deepEqual([...new Set(steps.map(step => step.args.at(-1)))].sort(), [...remotePythonClientTests].sort());
  for (const step of steps) {
    assert.equal(step.command, 'selected-python');
    assert.deepEqual(step.args.slice(0, -1), ['-B', 'packages/python-sdk/tests/run.py', '--pattern']);
  }
  const full = pythonClientSteps('selected-python');
  assert.deepEqual(full[1].args, ['packages/python-sdk/tests/run.py']);
  assert.deepEqual(full[2].args, ['-m', 'mypy', '--config-file',
    'packages/python-sdk/pyproject.toml', 'scripts/fixtures/python-client-types.py']);
});
