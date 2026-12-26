import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {runInstalledConnectorTableAcceptance} from './installed-connector-table-acceptance.mjs';

const duckdbLoads: string[] = [];
const hook = registerHooks({resolve(specifier, context, next) {
  if (specifier.startsWith('@duckdb/')) duckdbLoads.push(specifier);
  return next(specifier, context);
}});
try {
  const [{connect}, local, {openInstalledRemoteHttpHost}] = await Promise.all([
    import('@actql/node'), import('@actql/local-node'), import('@actql/local-node/http-host'),
  ]);
  assert.equal(Object.hasOwn(local, 'createInstalledConnectorTable'), false);
  const result = await runInstalledConnectorTableAcceptance({connect, openInstalledRemoteHttpHost,
    directory: join(process.cwd(), 'connector-table-hosts'),
    program: await readFile(new URL('./values.json', import.meta.url), 'utf8')});
  assert.deepEqual(duckdbLoads, [], 'connector-table startup must leave DuckDB unloaded');
  console.log('PACKED_CONNECTOR_TABLE', JSON.stringify(result));
} finally {
  hook.deregister();
}
