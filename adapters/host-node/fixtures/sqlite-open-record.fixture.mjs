import assert from 'node:assert/strict';
import {realpathSync} from 'node:fs';
import {createRequire, registerHooks} from 'node:module';
import {isAbsolute, join, relative, resolve, sep} from 'node:path';
import {DatabaseSync as NativeDatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

export * from 'node:sqlite';
export const sqliteOpens = [];
const recordedConnections = new WeakSet();
export const DatabaseSync = new Proxy(NativeDatabaseSync, {
  construct(target, args, newTarget) {
    const path = String(args[0]);
    sqliteOpens.push(path.startsWith('file:') ? fileURLToPath(path) : path);
    const connection = Reflect.construct(target, args, newTarget);
    recordedConnections.add(connection);
    return connection;
  },
});

// Record constructor attempts through new imports. Modules that already
// imported SQLite can still be observed when they open a delayed connection.
export function registerSqliteOpenRecorder() {
  const sqlite = createRequire(import.meta.url)('node:sqlite');
  const original = sqlite.DatabaseSync;
  const open = NativeDatabaseSync.prototype.open;
  NativeDatabaseSync.prototype.open = function (...args) {
    const result = Reflect.apply(open, this, args);
    if (!recordedConnections.has(this)) {
      recordedConnections.add(this);
      const path = this.location('main');
      if (path !== null) sqliteOpens.push(path);
    }
    return result;
  };
  const hooks = registerHooks({
    resolve(specifier, context, next) {
      if (specifier === 'node:sqlite' && context.parentURL !== import.meta.url &&
          context.conditions.includes('import')) return {url: import.meta.url, shortCircuit: true};
      return next(specifier, context);
    },
  });
  sqlite.DatabaseSync = DatabaseSync;
  return {
    deregister() {
      sqlite.DatabaseSync = original;
      NativeDatabaseSync.prototype.open = open;
      hooks.deregister();
    },
  };
}

function runJournalOpens(paths, combinedPath) {
  return {
    combined: paths.filter(path => path === combinedPath),
    legacy: paths.filter(path =>
      /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)),
  };
}

export function observeCombinedRunJournal(root, {requireCombined = true} = {}) {
  const physical = realpathSync(root);
  const directories = new Set([resolve(root), physical]);
  const firstOpen = sqliteOpens.length;
  return () => {
    const paths = sqliteOpens.slice(firstOpen).filter(path => [...directories].some(directory => {
      const suffix = relative(directory, path);
      return !isAbsolute(suffix) && !suffix.split(sep).includes('..');
    }));
    const {legacy, combined} = runJournalOpens(paths, join(physical, 'state', 'client.sqlite3'));
    assert.deepEqual(legacy, [], 'no legacy Run database may be opened or created');
    if (requireCombined) assert.ok(combined.length > 0, 'the Host must open the combined Run journal');
    return {combined: combined.length, legacy: legacy.length};
  };
}
