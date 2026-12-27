import {existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {observeTwoSourceProvider} from '../../../../scripts/fixtures/public-query-input.mjs';

type TextSourceRow = Readonly<{id: number; amount: string}>;

export async function prepareTextSourceInput(root: string, rows: readonly TextSourceRow[],
  requireFrom: string | URL = new URL('../node/package.json', import.meta.url), reuse = false) {
  const database = join(root, 'source.duckdb');
  const api = createRequire(requireFrom)('@duckdb/node-api') as typeof import('@duckdb/node-api');
  if (!reuse) {
    const initialize = !existsSync(database);
    const instance = await api.DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      if (initialize) {
        await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
        for (const row of rows) {
          const insert = await connection.prepare('INSERT INTO records VALUES (?, ?)');
          try {
            insert.bindDouble(1, row.id);
            insert.bindVarchar(2, row.amount);
            await insert.run();
          } finally {
            insert.destroySync();
          }
        }
      }
    } finally {
      connection.closeSync();
      instance.closeSync();
    }
  }
  const adoptedDatabase = (directory: string) => join(directory, 'source.duckdb');
  return {database, adoptedDatabase, observe(directory: string) {
    return observeTwoSourceProvider(api, {original: database, adopted: adoptedDatabase(directory)});
  }};
}
