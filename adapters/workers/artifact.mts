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

// Portable controls extracted from the reviewed runtime Core. These exact
// emitted modules retain its Core bindings and introduce no Node dependencies.
const runtimeCoreModules = [
  'adapters/host-common/content-capture-control.mjs',
  'adapters/host-common/content-generation-control.mjs',
  'adapters/host-common/effect-application-control.mjs',
  'adapters/host-common/ledger-usage.mjs',
  'adapters/host-common/output-export-control.mjs',
  'adapters/host-common/publication-progress-control.mjs',
  'adapters/host-common/remote-bundle-control.mjs',
  'adapters/host-common/remote-credential-control.mjs',
  'adapters/host-common/remote-site-control.mjs',
  'adapters/host-common/remote-standard-source-control.mjs',
  'adapters/host-common/remote-transfer-control.mjs',
  'adapters/host-common/runtime-execution-control.mjs',
  'adapters/host-common/runtime-content-inference-control.mjs',
  'adapters/host-common/runtime-content-publication-control.mjs',
  'adapters/host-common/runtime-captured-publication-control.mjs',
  'adapters/host-common/runtime-effect-capture-control.mjs',
  'adapters/host-common/runtime-effect-preparation-control.mjs',
  'adapters/host-common/runtime-effect-unit-result-control.mjs',
  'adapters/host-common/runtime-effect-artifact-control.mjs',
  'adapters/host-common/runtime-effect-recovery-control.mjs',
  'adapters/host-common/runtime-effect-preview-control.mjs',
  'adapters/host-common/runtime-effect-publication-control.mjs',
  'adapters/host-common/runtime-run-plan-control.mjs',
  'adapters/host-common/runtime-infer-admission-control.mjs',
  'adapters/host-common/runtime-infer-original-read-control.mjs',
  'adapters/host-common/runtime-model-preparation-control.mjs',
  'adapters/host-common/runtime-publication-contract-control.mjs',
  'adapters/host-common/runtime-publication-validation-control.mjs',
  'adapters/host-common/runtime-query-time-control.mjs',
  'adapters/host-common/runtime-result-delivery-control.mjs',
  'adapters/host-common/runtime-run-state-control.mjs',
  'adapters/host-common/runtime-tuple.mjs',
  'adapters/host-common/site-control.mjs',
];

// Only the reviewed portable controls enter the private finite bundle.
export const finiteRuntimeModules = [
  '_build/workers/modules/finite_bridge.mjs',
  'adapters/host-common/execution-sites.mjs',
  'adapters/host-common/task-observation.mjs',
  'adapters/host-common/authorization-gate.mjs',
  'adapters/host-common/managed-failure.mjs',
  'adapters/host-common/durable-result-payload.mjs',
  'adapters/host-common/publication-action.mjs',
  'adapters/host-common/runtime-core.mjs',
  ...runtimeCoreModules,
  'adapters/host-common/dispatch-failure-observation.mjs',
  'adapters/host-common/installed-effect-dependency-original.mjs',
  'adapters/host-common/ledger-contract.generated.mjs',
  'adapters/host-common/local-signing-metadata.mjs',
  'adapters/host-common/installation-preparation-metadata.mjs',
  'adapters/host-common/installation-preparation-fields.generated.mjs',
  'adapters/host-common/compiler-binding.generated.mjs',
  'packages/client-wire/index.mjs',
  'packages/client-wire/client-host.generated.js',
  'packages/client-wire/interactive-control.generated.js',
  'packages/client-wire/publication.generated.js',
  'adapters/host-common/runtime-result.mjs',
  'adapters/host-common/result-output-limits.mjs',
  'adapters/workers/finite.mjs',
  'adapters/workers/finite-runtime.mjs',
];

// Same audited private closure with an independent source-free test Owner.
export const finiteConformanceModules = [...finiteRuntimeModules,
  '_build/workers/modules/fixture.mjs',
  'adapters/workers/fixtures/relation-documents.mjs',
  'adapters/workers/finite-runtime-fixture.mjs'];

// The private builder and source inventory share the authored entry. This
// does not replace the reviewed module policy or emitted-artifact checks.
export const finiteRuntimeEntry = 'adapters/workers/finite-runtime.mjs';
