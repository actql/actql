import assert from 'node:assert/strict';
import {realpathSync} from 'node:fs';
import {registerHooks} from 'node:module';
import {isAbsolute, join, relative, resolve, sep} from 'node:path';
import {DatabaseSync as NativeDatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

export * from 'node:sqlite';
export const sqliteOpens = [];
export const DatabaseSync = new Proxy(NativeDatabaseSync, {
  construct(target, args, newTarget) {
    const path = String(args[0]);
    sqliteOpens.push(path.startsWith('file:') ? fileURLToPath(path) : path);
    return Reflect.construct(target, args, newTarget);
  },
});

// Install before loading the Host so its SQLite imports bind to the recorder.
export function registerSqliteOpenRecorder() {
  return registerHooks({
    resolve(specifier, context, next) {
      if (specifier === 'node:sqlite' && context.parentURL !== import.meta.url &&
          context.conditions.includes('import')) return {url: import.meta.url, shortCircuit: true};
      return next(specifier, context);
    },
  });
}

function runJournalOpens(paths, combinedPath) {
  return {
    combined: paths.filter(path => path === combinedPath),
    legacy: paths.filter(path =>
      /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)),
  };
}

export function observeCombinedRunJournal(root) {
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
    assert.ok(combined.length > 0, 'the Host must open the combined Run journal');
    return {combined: combined.length, legacy: legacy.length};
  };
}
