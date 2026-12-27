import test from 'node:test';
import assert from 'node:assert/strict';
import {checkWorkersArtifact} from './artifact.mjs';
import {build} from 'esbuild';
import {parse as parseJavaScript} from 'acorn';
import {mkdtempSync,mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {checkPureRuntime} from './moon-runtime.mjs';
import {generateCompilerBindings} from '../../scripts/generate-js-compiler-bindings.mjs';

type Dependency = Parameters<typeof checkWorkersArtifact>[0]['inputs'][string]['imports'][number];
function graph(dependency?: string, options: Partial<Dependency> = {}): {
  inputs: Parameters<typeof checkWorkersArtifact>[0]['inputs'];
  outputs: Record<string, {imports: Dependency[]}>;
} {
  return {
    inputs: {
      'worker.mjs': {imports: dependency ? [{path:dependency, kind:'import-statement', ...options}] : []},
      ...(dependency && !options.external ? {[dependency]:{imports:[]}} : {}),
    },
    outputs: {'bundle.mjs':{imports:[]}},
  };
}

test('resolved Workers graph rejects Node dependencies even if generated output erases them', () => {
  for (const name of ['node:fs', 'fs', 'fs/promises', 'child_process',
    'adapters/connectors/duckdb/node/host.mjs', 'adapters/host-node/entry.mjs',
    'node_modules/sneaky/index.js', 'addons/driver.node']) {
    assert.throws(() => checkWorkersArtifact(graph(name), 'export {};', ['worker.mjs', name]),
      /Workers(Module|Dependency)Rejected/, name);
  }
  assert.throws(() => checkWorkersArtifact(graph('unreviewed.mjs'), 'export {};', ['worker.mjs']),
    /WorkersDependencyRejected/);
});

test('unresolved and dynamic dependencies cannot escape source and artifact checks', () => {
  assert.throws(() => checkWorkersArtifact(graph('remote', {external:true}), '', ['worker.mjs','remote']),
    /WorkersDependencyRejected/);
  assert.throws(() => checkWorkersArtifact(graph('pure.mjs', {kind:'dynamic-import'}), '', ['worker.mjs','pure.mjs']),
    /WorkersDynamicDependency/);
  for (const source of ['import("./late.mjs")', 'export * from "./late.mjs"',
    'export {x} from "./late.mjs"']) {
    assert.throws(() => checkWorkersArtifact(graph(), source, ['worker.mjs']), /WorkersArtifactImport/);
  }
  const output = graph();
  output.outputs['bundle.mjs'].imports.push({path:'late.mjs',external:true} as Dependency);
  assert.throws(() => checkWorkersArtifact(output, '', ['worker.mjs']), /WorkersUnresolvedOutputImport/);
  checkWorkersArtifact(graph('pure.mjs'), 'const documentation = "node:fs";', ['worker.mjs','pure.mjs']);
});

test('actual bundler resolution catches a forbidden unused Connector removed from output', async t => {
  const directory = mkdtempSync(join(tmpdir(),'actql-worker-bundle-negative-'));
  t.diagnostic(`isolated injection retained: ${directory}`);
  mkdirSync(join(directory,'adapters/connectors/duckdb/node'),{recursive:true});
  writeFileSync(join(directory,'worker.mjs'),
    'import {unused} from "./adapters/connectors/duckdb/node/unused.mjs"; export const result = 1;');
  writeFileSync(join(directory,'adapters/connectors/duckdb/node/unused.mjs'),'export const unused = "native-addon-marker";');
  const result = await build({absWorkingDir:directory,entryPoints:['worker.mjs'],
    bundle:true,platform:'browser',format:'esm',metafile:true,write:false});
  assert.doesNotMatch(result.outputFiles[0].text,/native-addon-marker/);
  assert.throws(() => checkWorkersArtifact(result.metafile,result.outputFiles[0].text,Object.keys(result.metafile.inputs)),
    /Workers(Module|Dependency)Rejected/);
});

test('installed Effect original association has an exact import-free portable closure', async () => {
  const original = 'adapters/host-common/installed-effect-dependency-original.mjs';
  const result = await build({
    absWorkingDir: fileURLToPath(new URL('../../', import.meta.url)),
    entryPoints: [original], bundle: true, platform: 'browser', format: 'esm',
    metafile: true, write: false,
  });
  assert.deepEqual(Object.keys(result.metafile.inputs), [original]);
  assert.deepEqual(result.metafile.inputs[original].imports, []);
  const modules = [original];
  checkWorkersArtifact(result.metafile, result.outputFiles[0].text, modules);
  const sibling = 'adapters/host-common/installed-effect-dependency-unreviewed.mjs';
  assert.throws(() => checkWorkersArtifact(graph(sibling), 'export {};',
    ['worker.mjs', ...modules]), /WorkersDependencyRejected/);
  assert.throws(() => checkWorkersArtifact(graph('node:fs'), 'export {};',
    ['worker.mjs', ...modules]), /WorkersDependencyRejected/);
});

test('task observation has an explicitly reviewed dependency-free Workers graph', async () => {
  const result = await build({
    absWorkingDir: fileURLToPath(new URL('../../', import.meta.url)),
    entryPoints: ['adapters/host-common/task-observation.mjs'],
    bundle: true, platform: 'browser', format: 'esm',
    metafile: true, write: false,
  });
  assert.deepEqual(Object.keys(result.metafile.inputs), [
    'adapters/host-common/task-observation.mjs',
  ]);
  assert.deepEqual(result.metafile.inputs['adapters/host-common/task-observation.mjs'].imports, []);
  const modules = ['adapters/host-common/task-observation.mjs'];
  checkWorkersArtifact(result.metafile, result.outputFiles[0].text, modules);
});

test('task observation review does not admit an unreviewed sibling or dependency', () => {
  const sibling = 'adapters/host-common/task-observation-unreviewed.mjs';
  const modules = ['adapters/host-common/task-observation.mjs'];
  assert.throws(() => checkWorkersArtifact({
    inputs: {[sibling]: {imports: []}},
    outputs: {'bundle.mjs': {imports: []}},
  }, 'export {};', modules), /WorkersModuleRejected/);
  assert.throws(() => checkWorkersArtifact({
    inputs: {
      'adapters/host-common/task-observation.mjs': {
        imports: [{path: sibling, kind: 'import-statement'}],
      },
      [sibling]: {imports: []},
    },
    outputs: {'bundle.mjs': {imports: []}},
  }, 'export {};', modules), /WorkersDependencyRejected/);
});

test('original Credential metadata has only the reviewed portable Workers closure', async () => {
  const signing = 'adapters/host-common/local-signing-metadata.mjs';
  const preparation = 'adapters/host-common/installation-preparation-metadata.mjs';
  const fields = 'adapters/host-common/installation-preparation-fields.generated.mjs';
  const binding = 'adapters/host-common/compiler-binding.generated.mjs';
  const resultBinding = 'adapters/host-common/runtime-result.mjs';
  const result = await build({
    absWorkingDir: fileURLToPath(new URL('../../', import.meta.url)),
    entryPoints: [signing, preparation], bundle: true, platform: 'browser',
    format: 'esm', metafile: true, write: false, outdir: 'unused-output',
  });
  assert.deepEqual(Object.keys(result.metafile.inputs).sort(),
    [binding, resultBinding, signing, preparation, fields].sort());
  assert.deepEqual(result.metafile.inputs[fields].imports, []);
  assert.deepEqual(result.metafile.inputs[signing].imports.map(value => value.path), [resultBinding]);
  assert.deepEqual(result.metafile.inputs[preparation].imports.map(value => value.path).sort(),
    [resultBinding, fields].sort());
  const modules = [binding, resultBinding, signing, preparation, fields];
  for (const output of result.outputFiles) {
    checkWorkersArtifact(result.metafile, output.text, modules);
  }
});

test('original metadata review grants no sibling, Node or dynamic dependency allowance', () => {
  const signing = 'adapters/host-common/local-signing-metadata.mjs';
  const preparation = 'adapters/host-common/installation-preparation-metadata.mjs';
  const fields = 'adapters/host-common/installation-preparation-fields.generated.mjs';
  const sibling = 'adapters/host-common/installation-preparation-physical.mjs';
  const modules = [signing, preparation, fields,
    'adapters/host-common/compiler-binding.generated.mjs', 'adapters/host-common/runtime-result.mjs'];
  assert.throws(() => checkWorkersArtifact({inputs: {[sibling]: {imports: []}},
    outputs: {'bundle.mjs': {imports: []}}}, 'export {};', modules), /WorkersModuleRejected/);
  for (const metadata of [signing, preparation, fields]) {
    for (const dependency of [sibling, 'node:fs']) {
      assert.throws(() => checkWorkersArtifact({
        inputs: {[metadata]: {imports: [{path: dependency, kind: 'import-statement'}]}},
        outputs: {'bundle.mjs': {imports: []}},
      }, 'export {};', modules), /WorkersDependencyRejected/);
    }
    assert.throws(() => checkWorkersArtifact({
      inputs: {[metadata]: {imports: [{path: fields, kind: 'dynamic-import'}]},
        ...(metadata === fields ? {} : {[fields]: {imports: []}})},
      outputs: {'bundle.mjs': {imports: []}},
    }, 'export {};', modules), /WorkersDynamicDependency/);
  }
});

test('generated compiler binding has the exact canonical dependency-free Workers graph', async () => {
  const root = new URL('../../', import.meta.url);
  const binding = 'adapters/host-common/compiler-binding.generated.mjs';
  // Check both outputs against the authored TypeScript, not ignored bootstrap emit.
  generateCompilerBindings(root);
  const source = readFileSync(new URL(binding, root), 'utf8');
  checkPureRuntime(source);
  const result = await build({
    absWorkingDir: fileURLToPath(root), entryPoints: [binding],
    bundle: true, platform: 'browser', format: 'esm',
    metafile: true, write: false,
  });
  assert.deepEqual(Object.keys(result.metafile.inputs), [binding]);
  assert.deepEqual(result.metafile.inputs[binding].imports, []);
  const modules = [binding];
  checkWorkersArtifact(result.metafile, result.outputFiles[0].text, modules);
});

test('generated compiler binding review grants no sibling or dependency allowance', () => {
  const binding = 'adapters/host-common/compiler-binding.generated.mjs';
  const sibling = 'adapters/host-common/compiler-binding-unreviewed.mjs';
  const modules = [binding];
  assert.throws(() => checkWorkersArtifact({
    inputs: {[sibling]: {imports: []}}, outputs: {'bundle.mjs': {imports: []}},
  }, 'export {};', modules), /WorkersModuleRejected/);
  for (const dependency of [sibling, 'node:fs']) {
    assert.throws(() => checkWorkersArtifact({
      inputs: {[binding]: {imports: [{path: dependency, kind: 'import-statement'}]}},
      outputs: {'bundle.mjs': {imports: []}},
    }, 'export {};', modules), /WorkersDependencyRejected/);
  }
});

test('canonical Ledger projection has one exact import-free shared Workers graph', async () => {
  const leaf = 'adapters/host-common/ledger-contract.generated.mjs';
  const result = await build({absWorkingDir: fileURLToPath(new URL('../../', import.meta.url)),
    entryPoints: [leaf], bundle: true, platform: 'browser', format: 'esm',
    metafile: true, write: false});
  assert.deepEqual(Object.keys(result.metafile.inputs), [leaf]);
  assert.deepEqual(result.metafile.inputs[leaf].imports, []);
  checkPureRuntime(readFileSync(new URL('../../' + leaf, import.meta.url), 'utf8'));
  const modules = [leaf];
  checkWorkersArtifact(result.metafile, result.outputFiles[0].text, modules);
});

test('shared Ledger review keeps Node paths siblings and hidden dependencies rejected', () => {
  const leaf = 'adapters/host-common/ledger-contract.generated.mjs';
  const oldNode = 'adapters/host-node/ledger-contract.generated.mjs';
  const sibling = 'adapters/host-common/ledger-contract-physical.mjs';
  const modules = [leaf];
  assert.throws(() => checkWorkersArtifact({inputs: {[oldNode]: {imports: []}},
    outputs: {'bundle.mjs': {imports: []}}}, 'export {};', [...modules, oldNode]), /WorkersModuleRejected/);
  assert.throws(() => checkWorkersArtifact({inputs: {[sibling]: {imports: []}},
    outputs: {'bundle.mjs': {imports: []}}}, 'export {};', modules), /WorkersModuleRejected/);
  for (const dependency of [sibling, 'node:fs']) {
    assert.throws(() => checkWorkersArtifact({inputs: {[leaf]: {
      imports: [{path: dependency, kind: 'import-statement'}]}},
    outputs: {'bundle.mjs': {imports: []}}}, 'export {};', modules), /WorkersDependencyRejected/);
  }
  assert.throws(() => checkWorkersArtifact({inputs: {[leaf]: {
    imports: [{path: leaf, kind: 'dynamic-import'}]}}, outputs: {'bundle.mjs': {imports: []}}},
  'export {};', modules), /WorkersDynamicDependency/);
});

test('original dispatch failure DATA has one exact pure Workers dependency closure', async () => {
  const root = new URL('../../', import.meta.url);
  const module = 'adapters/host-common/dispatch-failure-observation.mjs';
  const binding = 'adapters/host-common/compiler-binding.generated.mjs';
  const source = readFileSync(new URL(module, root), 'utf8');
  const imports = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .filter(node => node.type === 'ImportDeclaration');
  assert.equal(imports.length, 1);
  assert.equal(imports[0].source.value, './compiler-binding.generated.mjs');
  checkPureRuntime(source.slice(0, imports[0].start) + source.slice(imports[0].end));
  checkPureRuntime(readFileSync(new URL(binding, root), 'utf8'));
  // Only this two-leaf, write:false browser bundle is needed for the artifact
  // guard. No formal Common, full Workers runtime or package is rebuilt.
  const result = await build({absWorkingDir: fileURLToPath(root), entryPoints: [module],
    bundle: true, platform: 'browser', format: 'esm', metafile: true, write: false});
  assert.deepEqual(Object.keys(result.metafile.inputs).sort(), [module, binding].sort());
  assert.deepEqual(result.metafile.inputs[module].imports.map(value => [value.path, value.kind]),
    [[binding, 'import-statement']]);
  assert.deepEqual(result.metafile.inputs[binding].imports, []);
  checkPureRuntime(result.outputFiles[0].text);
  const modules = [module, binding];
  checkWorkersArtifact(result.metafile, result.outputFiles[0].text, modules);
});

test('original dispatch failure classification grants no sibling Node external or dynamic allowance', () => {
  const module = 'adapters/host-common/dispatch-failure-observation.mjs';
  const binding = 'adapters/host-common/compiler-binding.generated.mjs';
  const sibling = 'adapters/host-common/dispatch-failure-observation-unreviewed.mjs';
  const nodeCaller = 'adapters/host-node/client-dispatch-diagnostic.mjs';
  const modules = [module, binding];
  assert.throws(() => checkWorkersArtifact({inputs: {[sibling]: {imports: []}},
    outputs: {'bundle.mjs': {imports: []}}}, 'export {};', modules), /WorkersModuleRejected/);
  for (const dependency of [sibling, 'node:fs', nodeCaller]) {
    assert.throws(() => checkWorkersArtifact({
      inputs: {[module]: {imports: [{path: dependency, kind: 'import-statement'}]}},
      outputs: {'bundle.mjs': {imports: []}},
    }, 'export {};', [...modules, nodeCaller]), /WorkersDependencyRejected/);
  }
  for (const edge of [{path: binding, kind: 'dynamic-import'},
    {path: binding, kind: 'require-call'},
    {path: binding, kind: 'import-statement', external: true}] satisfies Dependency[]) {
    assert.throws(() => checkWorkersArtifact({inputs: {[module]: {imports: [edge]}},
      outputs: {'bundle.mjs': {imports: []}}}, 'export {};', modules), /WorkersDynamicDependency|WorkersDependencyRejected/);
  }
  assert.throws(() => checkWorkersArtifact({inputs: {[module]: {imports: []}},
    outputs: {'bundle.mjs': {imports: [{path: binding}]}}}, 'export {};', modules), /WorkersUnresolvedOutputImport/);
});
