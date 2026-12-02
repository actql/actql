import assert from 'node:assert/strict';
import test from 'node:test';
import { body, boundFixture, executionCommand } from './fixture.mjs';
import type { ExecutionTarget } from './fixture.mjs';
import type { ExecutionBoundary } from './execute.mjs';
import { hash } from './inventory.mjs';
function evidence(target: ExecutionTarget = 'js') {
  const boundary: ExecutionBoundary = { version: 'actql-pipeline-execution-boundary/0.1', workspace: 'isolated-fixture',
    root: '/fixture', role: 'normal', sourceDigest: hash('actual source'), toolchainDigest: hash('tools'),
    environmentDigest: hash('environment'), fixtureDigest: hash(body), target, command: executionCommand(target) };
  const buildIdentity = hash(JSON.stringify(boundary));
  const fixture = boundFixture(boundary);
  const run = { target, exit: 0, sourceDigest: boundary.sourceDigest, boundary,
    command: executionCommand(target), buildIdentity, fixtureDigest: hash(fixture) };
  const log = `ACTQL_PIPELINE_BUILD:${buildIdentity}\nTotal tests: 1, passed: 1, failed: 0\n`;
  return { run, fixture, log };
}
test('target-bound fixtures stay byte-identical across all three builds', () => {
  assert.equal(evidence('js').fixture, evidence('wasm').fixture);
  assert.equal(evidence('js').fixture, evidence('native').fixture);
  assert.notEqual(evidence('js').run.buildIdentity, evidence('native').run.buildIdentity);
});

test('an explicit compiler job cap is bound into the diagnostic command and fixture', () => {
  const e = evidence('js');
  assert.deepEqual(executionCommand('js'), ['moon', 'test',
    'src/query_integration/relation_pipeline_batch_wbtest.mbt', '--target', 'js', '--deny-warn']);
  const command = executionCommand('js', 1);
  assert.deepEqual(command.slice(-3), ['--jobs', '1', '--deny-warn']);
  const boundary = {...e.run.boundary, command};
  const identity = hash(JSON.stringify(boundary));
  const fixture = boundFixture(boundary, {jobs: 1});
  assert.match(fixture, new RegExp(`ACTQL_PIPELINE_BUILD:${identity}`));
  assert.notEqual(fixture, e.fixture);
  for (const jobs of [0, -1, 1.5, Infinity, NaN, '1', null]) {
    assert.throws(() => executionCommand('js', jobs as number), /Invalid execution jobs/);
    assert.throws(() => boundFixture(boundary, {jobs: jobs as number}), /Invalid execution jobs/);
  }
});
