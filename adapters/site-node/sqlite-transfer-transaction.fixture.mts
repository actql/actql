// The Native Resident and HTTPS integration fixtures share this SQLite receiver.
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import type {DatabaseSync} from 'node:sqlite';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type FixtureSqliteScope = Readonly<{
  clientBindSqliteTransaction(database: DatabaseSync, prefix: string): Readonly<{
    run(write: boolean, action: () => void, observeRollback: () => void): void;
    assertUsable(): void;
  }>;
  clientThrowSqliteInitializationFailure(database: DatabaseSync, primaryFailure: unknown, owner: string): never;
}>;

const requireRuntime = createRequire(import.meta.url);
const runtimePath = fileURLToPath(new URL(
  '../../_build/js/release/build/platform_node/sqlite_scope/sqlite_scope.js', import.meta.url));

function sqliteScope(): FixtureSqliteScope {
  return requireRuntime(runtimePath) as FixtureSqliteScope;
}

export function createSqliteTransaction(database: DatabaseSync, prefix: string) {
  const owner = sqliteScope().clientBindSqliteTransaction(database, prefix);
  return Object.freeze({
    run<Result extends SynchronousRuntimeData>(body: () => Result, observeRollback = () => {}) {
      let result!: Result;
      owner.run(true, () => {result = body();}, observeRollback);
      return result;
    },
    assertUsable: owner.assertUsable,
  });
}

export function throwSqliteInitializationFailure(database: DatabaseSync, primaryFailure: unknown, owner: string): never {
  return sqliteScope().clientThrowSqliteInitializationFailure(database, primaryFailure, owner);
}
