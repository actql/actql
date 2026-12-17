import {copyFileSync, cpSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';

export function stagePreparedMoonDependencies(repository: string, scratch: string, cacheRoot?: string) {
  // Setup places the pinned fork and its locked dependency in .mooncakes.
  // Give each module its own root without changing its original metadata.
  const binding = join(repository, 'packages/sqlite-binding');
  const bindingRoot = join(scratch, 'sqlite-binding');
  const sqliteRoot = cacheRoot ? join(cacheRoot, 'mizchi/sqlite') : join(scratch, 'pinned-sqlite');
  const xRoot = cacheRoot ? join(cacheRoot, 'moonbitlang/x') : join(scratch, 'moonbitlang-x');
  const copyModule = {recursive: true, verbatimSymlinks: true};
  mkdirSync(bindingRoot);
  copyFileSync(join(binding, 'moon.mod'), join(bindingRoot, 'moon.mod'));
  cpSync(join(binding, 'src'), join(bindingRoot, 'src'), copyModule);
  cpSync(join(repository, '.mooncakes/mizchi/sqlite'), sqliteRoot, copyModule);
  cpSync(join(repository, '.mooncakes/moonbitlang/x'), xRoot, copyModule);
  return [
    {namespace: 'actql/sqlite_binding', version: '0.0.1', root: bindingRoot},
    {namespace: 'mizchi/sqlite', version: '0.3.2', root: sqliteRoot},
    {namespace: 'moonbitlang/x', version: '0.5.10', root: xRoot},
  ];
}
