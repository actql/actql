// Source audit for the installed runtime's MoonBit JavaScript boundary.
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {moonJsRuntimeBindingInventory} from './moon-js-runtime-binding-inventory.mjs';
import {worktreeMoonJsArrayBoundaries} from './moon-js-array-boundaries.mjs';
import {projectMoonJsRuntimeTypes} from './project-moon-js-runtime-types.mjs';

export function distributedMoonJsRuntimeTypes(root: string, boundaries = worktreeMoonJsArrayBoundaries(root, undefined, true)) {
  const inventory = moonJsRuntimeBindingInventory(root, boundaries);
  const projected = projectMoonJsRuntimeTypes(boundaries, inventory.operations);
  return {
    declarations: projected.declarations,
    audit: {
      compilerExports: boundaries.exports,
      distributedExports: inventory.operations.length,
      runtimeBindingProperties: inventory.runtimeProperties,
      consumerDeclarations: inventory.matches.map(({exports, ...consumer}) => ({...consumer,
        producers: exports.map(entry => ({packageName: entry.packageName,
          source: entry.source + ':' + entry.sourceLine, interface: entry.interface + ':' + entry.interfaceLine})),
      })),
      modules: Object.fromEntries(projected.modules),
      records: Object.fromEntries(projected.records),
      unresolvedExports: [...boundaries.unresolved, ...boundaries.unresolvedExternalFixtures],
    },
  };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const mode = process.argv[2];
  assert(process.argv.length === 3 && (mode === '--declarations' || mode === '--audit'),
    'Usage: generate-distributed-moon-js-runtime-types.mjs --declarations|--audit');
  const root = fileURLToPath(new URL('../', import.meta.url));
  const output = distributedMoonJsRuntimeTypes(root);
  process.stdout.write(mode === '--declarations' ? output.declarations : JSON.stringify(output.audit, null, 2) + '\n');
}
