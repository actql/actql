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
