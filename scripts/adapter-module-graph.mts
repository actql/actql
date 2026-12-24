// One import graph resolver for packaging and Connector implementation binding.
// URL-referenced I/O assets still come from the checked Host manifest.
import {join, resolve} from 'node:path';
import {buildSync} from 'esbuild';
import {sdkRuntimePackage} from './build-sdk-package.mjs';

// Preserve every resolved source input before a caller applies an ownership
// projection. Bare package imports remain external, as in ordinary packaging.
export function localModuleGraphInputs(root: string, entries: readonly string[], {external = []}: {external?: string[]} = {}) {
  entries = [...new Set(entries)];
  const graph = buildSync({entryPoints: entries as string[], bundle: true,
    packages: 'external', external, platform: 'node', format: 'esm', target: 'node22',
    metafile: true, write: false, absWorkingDir: root,
    outdir: join(root, '_build/local-node-adapter-graph')});
  return Object.keys(graph.metafile.inputs).sort();
}

// Packaging and Connector binding intentionally own only adapter inputs.
// The SDK package owns its separately compiled runtime. Its package graph and
// builder qualify that artifact independently of the Connector adapter sources.
export function adapterModuleGraph(root: string, entries: readonly string[],
  {external = []}: {external?: string[]} = {}) {
  entries = [...new Set(entries)];
  const paths = localModuleGraphInputs(root, entries, {
    external: [...sdkRuntimePackage.files.map(file => resolve(root, file)), ...external],
  })
    .filter(path => path.startsWith('adapters/'));
  if (paths.length < entries.length || entries.some(path => !paths.includes(path))) {
    throw new Error('IncompleteLocalNodeAdapterGraph');
  }
  return paths;
}
