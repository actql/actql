import assert from 'node:assert/strict';
import {readFile, readdir, writeFile} from 'node:fs/promises';
import {basename} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect, open} from '@actql/node';
import type {RunReference} from '@actql/sdk';

const phase = process.argv[2];
assert.ok(phase === 'submit' || phase === 'read' || phase === 'mock');
const legacy = new Set(['client-requests.sqlite3', 'checkpoint-journal.sqlite3',
  'effect-ledger.sqlite3', 'delivery-attempts.sqlite3']);
const observed = new WeakSet<DatabaseSync>();
const paths: string[] = [];

// The preload has already captured the constructor. Observe the deferred open
// and the first SQL on eagerly opened handles, including the old initializers.
for (const method of ['open', 'prepare', 'exec'] as const) {
  const original = DatabaseSync.prototype[method];
  Object.defineProperty(DatabaseSync.prototype, method, {
    ...Object.getOwnPropertyDescriptor(DatabaseSync.prototype, method),
    value(this: DatabaseSync, ...args: unknown[]) {
      const response = Reflect.apply(original, this, args);
      const path = this.location();
      if (path !== null && !observed.has(this)) {
        observed.add(this);
        paths.push(basename(path));
      }
      return response;
    },
  });
}

const client = phase === 'mock'
  ? await connect({mode: 'local', profile: 'mock', installation: {directory: '.actql'}})
  : await open();
try {
  const run = phase === 'read'
    ? await client.attach(JSON.parse(await readFile('run.json', 'utf8')) as RunReference)
    : await client.startSource('SELECT 42 AS n', {format: 'sql'});
  const signal = AbortSignal.timeout(20_000);
  assert.equal((await run.wait({signal})).status, 'succeeded');
  assert.deepEqual(await run.result('main').all({signal}), [{n: 42}]);
  if (phase === 'submit') await writeFile('run.json', JSON.stringify(run.ref), {flag: 'wx'});
} finally {
  await client.close();
}

assert.ok(paths.includes('client.sqlite3'), 'the installed Host used the combined Journal');
const oldDatabaseOpens = paths.filter(path => legacy.has(path)).length;
assert.equal(oldDatabaseOpens, 0);
assert.deepEqual((await readdir('.actql', {recursive: true})).filter(path => legacy.has(basename(path))), []);
console.log(JSON.stringify({phase, databases: [...new Set(paths)].sort(), oldDatabaseOpens}));
