// Build-time evidence: resolved source graph and emitted imports, not merely
// tree-shaken text. This does not sandbox malicious same-process plugins.
import {builtinModules} from 'node:module';
import {parse} from 'acorn';
import {walk} from './moon-runtime.mjs';
import type {Metafile} from 'esbuild';

type ArtifactGraph = {
  inputs: Readonly<Record<string, {imports: readonly Pick<Metafile['inputs'][string]['imports'][number], 'path' | 'kind' | 'external'>[]}>>;
  outputs: Readonly<Record<string, {imports: readonly unknown[]}>>;
};

const builtins = new Set(builtinModules.flatMap(name => [name, name.replace(/^node:/, '')]));
function forbidden(path: string) {
  return path.startsWith('node:') || builtins.has(path) ||
    /(?:^|\/)(?:host-node|duckdb-node|connectors-builtin)(?:\/|$)/.test(path) ||
    /(?:^|\/)connectors\/duckdb\/node(?:\/|$)/.test(path) ||
    /(?:^|\/)node_modules(?:\/|$)/.test(path) || /\.(?:node|dll|dylib|so)$/.test(path);
}

export function checkWorkersArtifact(metafile: ArtifactGraph, source: string, allowedModules: Iterable<string>) {
  const allow = new Set(allowedModules);
  for (const [path, module] of Object.entries(metafile.inputs)) {
    if (forbidden(path) || !allow.has(path)) throw new Error(`WorkersModuleRejected: ${path}`);
    for (const dependency of module.imports) {
      if (dependency.external || forbidden(dependency.path) || !allow.has(dependency.path)) {
        throw new Error(`WorkersDependencyRejected: ${path} -> ${dependency.path}`);
      }
      if (dependency.kind === 'dynamic-import' || dependency.kind === 'require-call') {
        throw new Error(`WorkersDynamicDependency: ${path}`);
      }
    }
  }
  for (const output of Object.values(metafile.outputs)) {
    if (output.imports.length) throw new Error('WorkersUnresolvedOutputImport');
  }
  walk(parse(source, {ecmaVersion:'latest', sourceType:'module'}), node => {
    if (node.type === 'ImportDeclaration' || node.type === 'ImportExpression' ||
        node.type === 'ExportAllDeclaration' ||
        node.type === 'ExportNamedDeclaration' && node.source) {
      throw new Error('WorkersArtifactImport');
    }
  });
}
