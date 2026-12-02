// Required source-side admission from ordinary distribution entrances. Actual
// archives, target behavior and installed acceptance remain separate checks.
import assert from 'node:assert/strict';
import {existsSync, realpathSync} from 'node:fs';
import {dirname, isAbsolute, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {npmInterfaceRoots, repositoryFiles} from './distribution-interface-roots.mjs';
import {sourceInterfaceClosure} from './source-interface-closure.mjs';
import {pythonInterfaceSources} from './python-interface-sources.mjs';
import {interfaceGenerationFreshness} from './interface-generation-freshness.mjs';
import {assertMoonJsArrayBoundaries, worktreeMoonJsArrayBoundaries} from './moon-js-array-boundaries.mjs';

import type {assertInterfaceCoverage} from './interface-inventory.mjs';
import type {viteInterfaceInventory} from './vite-interface-inventory.mjs';

type Module = Parameters<typeof assertInterfaceCoverage>[0]['modules'][number];
type ViteInputs = Pick<Awaited<ReturnType<typeof viteInterfaceInventory>>,
  'modules' | 'sourceArtifacts' | 'generated' | 'buildInputs'>;
type CheckOptions = {manifests?: readonly string[]; authoredEntrances?: readonly string[]};

// Validation evidence stays with this checker instance and original root. A
// serialized report cannot supply a different runtime-dependency resolution.
const checkedSources = new WeakMap<object, {root: string; modules: Map<string, Module>}>();
export function checkedOriginalInterface(root: string, module: string, checked: object) {
  const original = checkedSources.get(checked);
  assert(original && original.root === realpathSync(root), 'Untrusted checked interface source');
  const value = original.modules.get(module);
  assert(value, `Missing checked original interface: ${module}`);
  return structuredClone(value);
}

export async function checkInterfaceOwners(root: string, {manifests = [], authoredEntrances = []}: CheckOptions = {}) {
  root = resolve(root);
  const files = repositoryFiles(root);
  assertMoonJsArrayBoundaries(worktreeMoonJsArrayBoundaries(root, files));
  const allRoots = npmInterfaceRoots(root, files);
  const python = pythonInterfaceSources(root);
  const allManifests = new Set([...allRoots, ...python.roots].map(value => value.manifest));
  assert(new Set(manifests).size === manifests.length, 'Duplicate interface manifest selection');
  for (const manifest of manifests) assert(allManifests.has(manifest), `Unknown normal interface manifest: ${manifest}`);
  const roots = manifests.length ? allRoots.filter(value => manifests.includes(value.manifest)) : [...allRoots];
  // Follow actual declared workspace dependencies, including lazy providers.
  for (let index = 0; index < roots.length; index++) for (const dependency of roots[index].dependencies) {
    const target = allRoots.find(value => value.name === dependency);
    if (target && !roots.includes(target)) roots.push(target);
  }
  const configs = files.filter(path => /(?:^|\/)vite\.config\.[cm]?[jt]s$/u.test(path) &&
    roots.some(value => dirname(value.manifest) === dirname(path)));
  let vite: ViteInputs = {modules: [], sourceArtifacts: [], generated: [], buildInputs: []};
  if (configs.length) {
    const {viteInterfaceInventory} = await import('./vite-interface-inventory.mjs');
    vite = await viteInterfaceInventory(root, configs, {workingDirectories:
      Object.fromEntries(configs.map(config => [config,
        dirname(roots.find(value => dirname(value.manifest) === dirname(config))!.manifest)]))});
  }
  const source = await sourceInterfaceClosure(root, {distributionRoots: roots, generatedInputs: vite.sourceArtifacts, authoredEntrances});
  assert.deepEqual(source.unresolvedEntrances, [], 'Unresolved normal distribution entrances');
  const pythonRoots = manifests.length ? python.roots.filter(value => manifests.includes(value.manifest)) : python.roots;
  const pythonMembers = new Set(pythonRoots.flatMap(value => value.entrances));
  const modules = new Map<string, Module>();
  for (const module of [...source.modules, ...source.types, ...vite.modules,
    ...python.modules.filter(value => pythonMembers.has(value.module))]) {
    const previous = modules.get(module.module);
    if (previous) assert.deepEqual(previous, module, `Conflicting normal interface source: ${module.module}`);
    modules.set(module.module, module);
  }
  assert(modules.size, 'No normal product interfaces discovered');
  for (const module of modules.values()) {
    assert(!module.unresolvedSyntax?.length, `Unresolved interface syntax: ${module.module}`);
  }
  // A tiny external-source fixture without this generator has no privileged
  // compiler outputs. It cannot supply approvals through its sidecars.
  const freshness = existsSync(resolve(root, 'scripts/generate-js-compiler-bindings.mjs'))
    ? interfaceGenerationFreshness(root) : undefined;
  const result = {qualification: 'normal source interface discovery only', modules: modules.size};
  const checked = {qualification: 'required normal source/generation interface check; not artifact or runtime acceptance',
    result, modules: [...modules.values()], roots, pythonRoots, runtimeBindings: source.runtimeBindings,
    artifacts: source.artifacts, moon: source.moon, generated: vite.generated,
    configuredOutputs: vite.sourceArtifacts,
    buildInputs: vite.buildInputs, freshness: freshness && {qualification: freshness.qualification, checked: freshness.checked},
    generatedQualification: freshness?.generated};
  checkedSources.set(checked, {root: realpathSync(root),
    modules: new Map([...modules].map(([name, value]) => [name, structuredClone(value)]))});
  return checked;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  let root = fileURLToPath(new URL('../', import.meta.url));
  const manifests = [];
  for (let index = 2; index < process.argv.length; index++) {
    const option = process.argv[index], value = process.argv[++index];
    assert(value && ['--root', '--manifest'].includes(option), 'Invalid required interface check option');
    if (option === '--root') root = resolve(value);
    else {
      assert(!isAbsolute(value) && !relative('.', value).startsWith('..'), 'Escaped interface manifest selection');
      manifests.push(value);
    }
  }
  const checked = await checkInterfaceOwners(root, {manifests});
  console.log(JSON.stringify({...checked.result, qualification: checked.qualification,
    generationChecks: checked.freshness?.checked.length ?? 0,
    compiledArtifactReferences: checked.artifacts.length, artifactAcceptance: 'not-executed', newProductE2E: 0}));
}
