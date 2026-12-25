import {copyFileSync, cpSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';

const copyModule = {recursive: true, verbatimSymlinks: true};

// Toolchain setup selects the pinned fork and its locked dependency in
// .mooncakes. External workspaces and fresh pack use those same inputs.
function stageRegistryModules(repository: string, destination: string, inCache: boolean) {
  const modules = [
    {namespace: 'mizchi/sqlite', version: '0.3.2', directory: 'pinned-sqlite'},
    {namespace: 'moonbitlang/x', version: '0.5.10', directory: 'moonbitlang-x'},
  ];
  return modules.map(({namespace, version, directory}) => {
    const root = join(destination, inCache ? namespace : directory);
    cpSync(join(repository, '.mooncakes', namespace), root, copyModule);
    return {namespace, version, root};
  });
}

export function stagePreparedMoonCache(repository: string, cacheRoot: string) {
  stageRegistryModules(repository, cacheRoot, true);
}

export function stagePreparedMoonDependencies(repository: string, scratch: string, cacheRoot?: string) {
  const binding = join(repository, 'packages/sqlite-binding');
  const bindingRoot = join(scratch, 'sqlite-binding');
  mkdirSync(bindingRoot);
  copyFileSync(join(binding, 'moon.mod'), join(bindingRoot, 'moon.mod'));
  cpSync(join(binding, 'src'), join(bindingRoot, 'src'), copyModule);
  return [
    {namespace: 'actql/sqlite_binding', version: '0.0.1', root: bindingRoot},
    ...stageRegistryModules(repository, cacheRoot || scratch, Boolean(cacheRoot)),
  ];
}
