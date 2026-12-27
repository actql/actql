// Inventory compiler exports, then annotate them with matching TypeScript consumers.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {basename, dirname, join, relative} from 'node:path';
import ts from 'typescript';
import {productionRuntimeModules} from '../adapters/workers/moon-runtime.mjs';
import {repositoryFiles} from './distribution-interface-roots.mjs';
import {runtimePackageInputs} from './runtime-package-inputs.mjs';
import type {worktreeMoonJsArrayBoundaries} from './moon-js-array-boundaries.mjs';

type Boundaries = ReturnType<typeof worktreeMoonJsArrayBoundaries>;
type Export = Boundaries['joinedExports'][number];
type Binding = ts.MethodSignature | ts.PropertySignature | ts.FunctionDeclaration;
type Match = {file: string; line: number; jsExport: string; group: string;
  kind: 'scoped-declaration'; returnType: string | undefined; exports: Export[]};

export function moonJsRuntimeBindingInventory(root: string, boundaries: Boundaries,
  files = repositoryFiles(root)) {
  const plans = runtimePackageInputs(root);
  const producers = new Map(Object.entries(plans).map(([name, plan]) =>
    [name, new Set(plan.sources.map(directory => 'src/' + directory))]));
  const workerOwners = new Set(productionRuntimeModules.map(([, owner]) => 'src/' + owner));
  const distributedOwners = new Set([...workerOwners, ...[...producers.values()].flatMap(owners => [...owners])]);
  const operations = boundaries.joinedExports.filter(entry => distributedOwners.has(dirname(entry.interface)));
  // The installed Host loads the shared ABI privately. Its entry comes
  // from the same distribution plan as the runtime assets, with no npm
  // subpath exporting the compiler's JavaScript module itself.
  const local = plans['local-node'];
  const localFiles = new Set(local.files);
  const localOwners = local.sources.filter(directory => localFiles.has(
    'packages/local-node/_build/js/release/build/' + directory + '/' + basename(directory) + '.js'));
  assert(localOwners.some(directory => workerOwners.has('src/' + directory)),
    'Missing shared runtime from the installed Node distribution');
  const candidates = new Map<string, Export[]>();
  for (const entry of operations) {
    const prior = candidates.get(entry.jsExport) ?? [];
    prior.push(entry);
    candidates.set(entry.jsExport, prior);
  }

  const matches: Match[] = [];
  const seen = new Set<string>();

  function match(node: Binding, group: string, owners: ReadonlySet<string>) {
    if (!node.name || !ts.isIdentifier(node.name) && !ts.isStringLiteral(node.name)) return;
    const source = node.getSourceFile();
    const file = relative(root, source.fileName);
    const key = [file, node.getStart(), group].join(':');
    if (seen.has(key)) return;
    seen.add(key);
    const jsExport = node.name.text;
    const exports = candidates.get(jsExport)?.filter(entry => owners.has(dirname(entry.interface)));
    if (!exports?.length) return;
    const line = source.getLineAndCharacterOfPosition(node.getStart()).line + 1;
    matches.push({file, line, jsExport, group, kind: 'scoped-declaration',
      returnType: node.type?.getText(source), exports});
  }

  for (const file of files) {
    if (!/\.[mc]?ts$/u.test(file) || /(?:\.test|\.fixture|_test|_wbtest|_bbtest)\./u.test(file)) continue;
    const group = file.startsWith('packages/') ? file.split('/')[1] :
      file.startsWith('adapters/host-node/') || file.startsWith('adapters/local-node/') ? 'local-node' :
      file.startsWith('adapters/workers/') ? 'workers' : undefined;
    const owners = group === 'workers' ? workerOwners : group === undefined ? undefined : producers.get(group);
    if (!group || !owners) continue;
    const filename = join(root, file);
    const source = ts.createSourceFile(filename, readFileSync(filename, 'utf8'), ts.ScriptTarget.Latest, true);
    const visit = (node: ts.Node) => {
      if (ts.isMethodSignature(node) || ts.isPropertySignature(node) ||
          ts.isFunctionDeclaration(node) && ts.isModuleBlock(node.parent)) {
        match(node, group, owners);
      }
      ts.forEachChild(node, visit);
    };
    visit(source);
  }

  return {matches, operations};
}
