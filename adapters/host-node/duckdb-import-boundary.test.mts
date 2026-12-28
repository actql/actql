import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';

const root = fileURLToPath(new URL('../../', import.meta.url));
function child(code: string, cwd = root) {
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', code],
    {cwd, encoding: 'utf8', timeout: 30_000});
  assert.equal(result.status, 0, result.stdout + result.stderr);
}

test('ordinary Local imports and DuckDB configuration load no physical runtime', () => {
  child(`
    import assert from 'node:assert/strict';
    import {registerHooks} from 'node:module';
    registerHooks({resolve(specifier, context, next) {
      const resolved = next(specifier, context);
      assert.equal(resolved.url.includes('node_modules/@duckdb/'), false);
      for (const name of ['host', 'session', 'physical-instance', 'physical-values', 'physical-appender', 'bounded-vector']) {
        assert.equal(resolved.url.endsWith('/duckdb/node/' + name + '.mjs'), false);
      }
      return resolved;
    }});
    await import('./adapters/host-node/installed-site-initialization.mjs');
    const {validateLimits} = await import('./adapters/connectors/duckdb/node/configuration.mjs');
    const selected = validateLimits({
      maxRows: 16, maxCells: 32, maxTransportBytes: 8192, maxSqlBytes: 4096,
      maxParameters: 2, maxColumns: 2, memoryBytes: 134217728, threads: 1,
    });
    assert.equal(selected.maxRows, 16);
  `);
});

test('selected DuckDB reports an incomplete standard Node installation', async t => {
  // The distribution job's TMPDIR is in the checkout, where Node resolves the
  // installed driver through an ancestor node_modules.
  const directory = await mkdtemp(join(process.env.RUNNER_TEMP ?? tmpdir(), 'actql-duckdb-missing-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  await copyFile(new URL('../connectors/duckdb/node/native-runtime.mjs', import.meta.url),
    join(directory, 'native-runtime.mjs'));
  child(`
    import assert from 'node:assert/strict';
    import {createRequire} from 'node:module';
    import {loadDuckDBCooperativeRuntime, loadInstalledEngine} from './native-runtime.mjs';
    assert.throws(() => createRequire(import.meta.url).resolve('@duckdb/node-api'),
      {code: 'MODULE_NOT_FOUND'});
    for (const load of [loadDuckDBCooperativeRuntime, loadInstalledEngine]) {
      await assert.rejects(load(), error => {
        assert.equal(error.code, 'DuckDBDependencyUnavailable');
        assert.match(error.message, /reinstall the standard Node package/u);
        assert.equal(error.cause.code, 'ERR_MODULE_NOT_FOUND');
        assert.ok(error.cause.message.includes('@duckdb/node-api'));
        return true;
      });
    }
  `, directory);
});
