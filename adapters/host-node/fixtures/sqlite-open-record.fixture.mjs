import {DatabaseSync as NativeDatabaseSync} from 'node:sqlite';

export * from 'node:sqlite';
export const sqliteOpens = [];
export const DatabaseSync = new Proxy(NativeDatabaseSync, {
  construct(target, args, newTarget) {
    sqliteOpens.push(String(args[0]));
    return Reflect.construct(target, args, newTarget);
  },
});
