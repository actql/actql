import assert from 'node:assert/strict';
import {existsSync, realpathSync} from 'node:fs';
import {createRequire, registerHooks} from 'node:module';
import {basename, dirname, join, resolve, sep} from 'node:path';
import {DatabaseSync as NativeDatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

export * from 'node:sqlite';
const legacyJournals = new Set(['client-requests.sqlite3', 'checkpoint-journal.sqlite3',
  'effect-ledger.sqlite3', 'delivery-attempts.sqlite3']);
let recordOpen: ((location: string | URL) => void) | undefined;
export const DatabaseSync = new Proxy(NativeDatabaseSync, {
  construct(target, args, newTarget) {
    recordOpen?.(args[0]);
    return Reflect.construct(target, args, newTarget);
  },
});

const {localSqliteCombinedFormat} = await import(new URL('./adapters/store-local/local-sqlite-format.generated.mjs',
  import.meta.resolve('@actql/local-node')).href) as typeof import('../../adapters/store-local/local-sqlite-format.generated.mjs');

function requestedPath(path: string) {
  const absolute = resolve(path);
  try {return join(realpathSync(dirname(absolute)), basename(absolute));}
  catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    if (code !== 'ENOENT' && code !== 'ENOTDIR') throw error;
    return absolute;
  }
}

export function observePackedQueryJournal() {
  assert.equal(recordOpen, undefined, 'one Journal observer per packed process');
  const bindings = new Set<Pick<typeof import('node:sqlite'), 'DatabaseSync'>>([
    createRequire(import.meta.url)('node:sqlite'), process.getBuiltinModule('node:sqlite')!,
  ]);
  const oldOpens = new Map<string, number>();
  const combinedOpenAttempts = new Set<string>();
  const opened = new Set<string>();
  const begun = new Map<string, number>();
  const writes = new Map<string, number>();
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const countBegin = (db: NativeDatabaseSync, sql: string) => {
    const path = db.location();
    if (path !== null && /^BEGIN(?:\s|;|$)/iu.test(sql.trimStart())) {
      begun.set(path, (begun.get(path) ?? 0) + 1);
      if (/^BEGIN\s+IMMEDIATE(?:\s|;|$)/iu.test(sql.trimStart()))
        writes.set(path, (writes.get(path) ?? 0) + 1);
    }
  };
  const execHost = NativeDatabaseSync.prototype.exec;
  NativeDatabaseSync.prototype.exec = function(this: NativeDatabaseSync, sql: string) {
    countBegin(this, sql);
    return Reflect.apply(execHost, this, [sql]);
  };
  const prepareHost = NativeDatabaseSync.prototype.prepare;
  NativeDatabaseSync.prototype.prepare = function(this: NativeDatabaseSync, sql: string) {
    // The combined journal may construct a closed handle and open it later.
    countBegin(this, sql);
    const statement = Reflect.apply(prepareHost, this, [sql]);
    const actual = this.location();
    if (actual !== null) opened.add(actual);
    return statement;
  };
  recordOpen = location => {
    const text = String(location);
    const path = location instanceof URL || text.startsWith('file:') ? fileURLToPath(text) : text;
    // Count attempts too, including a legacy path SQLite could not open.
    if (legacyJournals.has(basename(path))) {
      const file = requestedPath(path);
      oldOpens.set(file, (oldOpens.get(file) ?? 0) + 1);
    }
    if (basename(path) === journalDatabaseFile) combinedOpenAttempts.add(requestedPath(path));
  };
  const originals = [...bindings].map(binding => {
    const original = binding.DatabaseSync;
    binding.DatabaseSync = DatabaseSync;
    return () => {binding.DatabaseSync = original;};
  });
  const esm = registerHooks({resolve(specifier, context, next) {
    // Experimental node:sqlite exports do not follow the mutable builtin binding.
    if (specifier === 'node:sqlite' && context.parentURL !== import.meta.url &&
        context.conditions.includes('import')) return {url: import.meta.url, shortCircuit: true};
    return next(specifier, context);
  }});

  function counts(directory: string, requireCombined = false) {
    const root = realpathSync(directory);
    const legacy = join(root, 'requests', 'client-requests.sqlite3');
    const combined = join(root, stateDirectory, journalDatabaseFile);
    const candidates = [combined, legacy].filter(path => opened.has(path));
    assert.equal(candidates.length, 1,
      `Expected one request Journal opened by the Host at ${root}; opened ${candidates.join(', ') || 'none'}`);
    const [path] = candidates;
    if (requireCombined) assert.equal(path, combined, 'configured Source opens the combined Journal');
    if (path === combined) {
      const legacyOpens = [...oldOpens].filter(([file]) => file.startsWith(root + sep));
      assert.deepEqual(legacyOpens, [], 'combined Host leaves all four old Journals unopened');
    }
    const journal = new NativeDatabaseSync(path, {readOnly: true, allowExtension: false});
    try {
      journal.exec('BEGIN');
      const prepare = prepareHost.bind(journal);
      if (path === combined) {
        assert.equal(prepare('PRAGMA application_id').get()?.application_id, localSqliteCombinedFormat.applicationId);
      }
      const row = prepare(path === combined ? `SELECT COUNT(*) AS runs,
        COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.dispatch_reserved')), 0) AS dispatchReservations,
        COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.physical_start_claimed')), 0) AS physicalReservations
        FROM actql_records WHERE namespace = 'client_runs'` : `SELECT COUNT(*) AS runs,
        COALESCE(SUM(dispatch_reserved), 0) AS dispatchReservations,
        COALESCE(SUM(physical_start_reserved), 0) AS physicalReservations FROM client_requests`).get()!;
      return {runs: row.runs as number, dispatchReservations: row.dispatchReservations as number,
        physicalReservations: row.physicalReservations as number};
    } finally {
      journal.close();
    }
  }

  return {
    counts,
    assertNoJournal(directory: string) {
      const root = realpathSync(directory);
      const combined = join(root, stateDirectory, journalDatabaseFile);
      assert.equal(combinedOpenAttempts.has(combined) || opened.has(combined) || existsSync(combined),
        false, 'accountless HTTPS must leave the combined Journal unopened and uncreated');
      assert.deepEqual([...oldOpens.keys()].filter(file => file.startsWith(root + sep)), [],
        'accountless HTTPS must leave all four old Journals unopened');
    },
    databaseFiles(directory: string) {
      const root = realpathSync(directory);
      return {
        combined: Number(opened.has(join(root, stateDirectory, journalDatabaseFile))),
        legacy: [...oldOpens.keys()].filter(file => file.startsWith(root + sep)).map(file => basename(file)).sort(),
      };
    },
    transactionCount(directory: string) {
      const root = realpathSync(directory);
      const paths = [join(root, stateDirectory, journalDatabaseFile), join(root, 'requests', 'client-requests.sqlite3')];
      return paths.reduce((total, path) => total + (begun.get(path) ?? 0), 0);
    },
    writeCount(directory: string) {
      return writes.get(join(realpathSync(directory), stateDirectory, journalDatabaseFile)) ?? 0;
    },
    restore() {
      esm.deregister();
      for (const undo of originals) undo();
      NativeDatabaseSync.prototype.prepare = prepareHost;
      NativeDatabaseSync.prototype.exec = execHost;
      recordOpen = undefined;
    },
  };
}
