import assert from 'node:assert/strict';
import test from 'node:test';
import {releaseVectorScalarEnvironment} from './release-vector-scalar-fixtures.mjs';

test('release consumer cannot inherit checkout loaders runtime paths or another selected corpus', () => {
  const base = {NODE_PATH: '/checkout/modules', NODE_OPTIONS: '--import=/checkout/overlay.mjs',
    MOON_HOME: '/checkout/toolchain', MOON_EXPERIMENTAL_CORE_OVERRIDE: '/checkout/core',
    ACTQL_LOCAL_SOURCE_PROFILE: '/checkout/source.json', ACTQL_PACKED_CLIENT_PACKAGES: '/old/cohort',
    ACTQL_TEST_QUERY_TRANSPORT: 'wrong', ACTQL_TEST_PRESERVE_SCRATCH: '1', PATH: '/checkout/bin',
    npm_config_registry: 'https://wrong.invalid', harmless: 'retained'};
  const before = {...base};
  const env = releaseVectorScalarEnvironment(base, {registry: 'http://127.0.0.1:1234/',
    root: '/private/tmp/consumer', node: '/pinned/node/bin/node'});
  assert.deepEqual(base, before);
  assert.equal(env.PATH, '/pinned/node/bin:/usr/bin:/bin:/usr/sbin:/sbin');
  assert.equal(env.npm_config_registry, 'http://127.0.0.1:1234/');
  assert.equal(env.npm_config_cache, '/private/tmp/consumer/npm-cache');
  assert.equal(env.harmless, 'retained');
  for (const key of Object.keys(base).filter(key => key.startsWith('ACTQL_') || key.startsWith('MOON_') ||
    ['MOON_HOME', 'NODE_PATH', 'NODE_OPTIONS'].includes(key))) assert.equal(Object.hasOwn(env, key), false);
});
