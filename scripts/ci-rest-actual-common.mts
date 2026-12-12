// Selected compiled-boundary controls, using the Host job's already-built
// original Common namespace. Canned page ports are a separate test selection.
import assert from 'node:assert/strict';
import {isAbsolute, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {countRegisteredNodeTests, runFocusedTests} from './test-execution.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));

export function runRestActualCommon({env = process.env, run = runFocusedTests,
  discover = countRegisteredNodeTests}:
  {env?: NodeJS.ProcessEnv; run?: typeof runFocusedTests; discover?: typeof countRegisteredNodeTests} = {}) {
  assert(typeof env.ACTQL_METADATA_COMMON_RUNTIME === 'string' &&
    isAbsolute(env.ACTQL_METADATA_COMMON_RUNTIME),
  'Select the original prepared Host Common through ACTQL_METADATA_COMMON_RUNTIME');
  const pattern = /^(?:REST actual (?:Common|checked GET capacity preserves original reference Options$)|metadata control without bindControl refuses credential HTTP before claim or send$)/u;
  const files = ['adapters/host-node/rest-source-page-typed.test.mjs',
    'adapters/site-node/installation-metadata-https.integration.test.mjs'];
  const expectedTests = discover(files, pattern, {cwd: root, env});
  return run('node', ['--test-name-pattern', pattern.source, ...files],
    {cwd: root, env, expectedTests, requireAllPassed: true, timeout: 120000});
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  assert.equal(process.argv.length, 2, 'ci-rest-actual-common.mjs accepts no selection overrides');
  process.exitCode = runRestActualCommon();
}
