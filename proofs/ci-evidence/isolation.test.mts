import test, {type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, mkdirSync, readFileSync, writeFileSync, chmodSync, lstatSync, symlinkSync, rmSync, existsSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, dirname} from 'node:path';
import {execFileSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {mutationSourcePaths, stageMutationSource, pipelinePristineSourcePaths, stagePipelinePristineSource, pipelineChild, copyRegular, stageDistribution, loaderPaths,
  isolatedRunArguments, scratchDockerfile, mutationSnapshotExtras, isolatedEnvironment, isolatedSourceFiles, checkImageDefinition} from './isolation.mjs';
import {snapshot} from '../bounded-session/evidence.mjs';
import {scratchCompilerConfigs, scratchOriginal, scratchRuntime, resourceOriginal, resourceRuntime, snapshotFilePaths} from '../relation-pipeline/inventory.mjs';
import {pipelineFixedJsSourcePaths, stagePipelineFixedJsSource, pipelineFixedJsChild, localIsolatedRunArguments} from './isolation.mjs';
import {gitTree, hash, type SourceTree} from './inputs.mjs';
import {snapshotFromGit, checkMutationCheckout} from './isolated-runtime.mjs';

type FixtureEntry = NonNullable<ReturnType<SourceTree['entries']['get']>>;
type FixtureTree = ReturnType<typeof sources>['tree'];

const temporary = (t: TestContext) => {
  const path = mkdtempSync(join(tmpdir(), 'actql-isolated-input-test-'));
  t.after(() => rmSync(path, {recursive: true, force: true})); return path;
};
function sources() {
  const bodies = new Map<string, string>([
    ['src/unused_kernel/fixture.mbt', 'must not be staged or read by the child snapshot'],
    ['src/bounded_execution/moon.pkg', 'import { "actql/actql/transitive" }'],
    ['src/connectors/local/moon.pkg', ''],
    ['src/query_integration/moon.pkg', ''],
    ['src/transitive/moon.pkg', ''], ['src/transitive/value.mbt', 'required imported input'],
    ['src/connectors/local/provider.mbt', 'production'],
    ['proofs/bounded-session/mutations.mjs', 'original mutation action'],
    ['proofs/bounded-session/evidence.mjs', 'original snapshot'],
    ...isolatedSourceFiles.map(path => [path, path] as const),
    ...mutationSnapshotExtras.map(path => [path, path] as const),
    ['unrelated/private.txt', 'must not enter the image'],
  ]);
  return {bodies, tree: {entries: new Map<string, FixtureEntry>([...bodies.keys()].map(path => [path, {kind: 'blob', mode: '100644'}])),
    read: (path: string) => Buffer.from(bodies.get(path)!)}};
}

test('stage the actual snapshot input set, preserving independently obtained Git bytes/modes', t => {
  const {tree, bodies} = sources(), destination = temporary(t);
  tree.entries.get('src/connectors/local/provider.mbt')!.mode = '100755';
  const paths = mutationSourcePaths(tree);
  assert(!paths.includes('src/unused_kernel/fixture.mbt')); assert(!paths.includes('unrelated/private.txt'));
  assert(paths.includes('src/transitive/value.mbt'));
  assert(mutationSnapshotExtras.every(path => paths.includes(path)));
  const staged = stageMutationSource({tree, destination});
  assert.equal(staged.files.length, paths.length);
  for (const path of paths) assert.equal(readFileSync(join(destination, 'source', path), 'utf8'), bodies.get(path));
  assert.equal(existsSync(join(destination, 'source/src/unused_kernel/fixture.mbt')), false);
  const actualSnapshot = snapshot(join(destination, 'source'));
  assert(!Object.hasOwn(actualSnapshot.sources, 'src/unused_kernel/fixture.mbt'));
  assert(Object.hasOwn(actualSnapshot.sources, 'src/transitive/value.mbt'));
  assert.equal(lstatSync(join(destination, 'source/src/connectors/local/provider.mbt')).mode & 0o777, 0o755);
  assert.throws(() => stageMutationSource({tree, destination}), /EEXIST/u);
});

test('missing, symlink, submodule and traversal source entries cannot be copied as normal source', () => {
  for (const change of [
    (tree: FixtureTree) => tree.entries.delete(mutationSnapshotExtras[2]),
    (tree: FixtureTree) => tree.entries.get('src/connectors/local/provider.mbt')!.mode = '120000',
    (tree: FixtureTree) => (tree.entries.get('src/connectors/local/provider.mbt')! as {kind: string}).kind = 'commit',
    (tree: FixtureTree) => tree.entries.set('src/connectors/local/../outside', {kind: 'blob', mode: '100644'}),
  ]) {
    const {tree} = sources(); change(tree); assert.throws(() => mutationSourcePaths(tree));
  }
});

test('Session staging refuses missing or linked ordinary CJS and reviewed inventory dependencies', () => {
  for (const path of ['adapters/host-node/ordinary-node-resource-runtime.cjs',
    'proofs/relation-pipeline/proof-runner-extension.mjs']) {
    for (const missing of [true,false]) {
      const {tree} = sources();
      if (missing) tree.entries.delete(path);
      else tree.entries.get(path)!.mode = '120000';
      assert.throws(() => mutationSourcePaths(tree));
    }
  }
});

test('unknown imports expand the physical source set while remaining ineligible for narrowed reuse', t => {
  const {tree, bodies} = sources(), destination = temporary(t);
  bodies.set('src/query_integration/moon.pkg', 'import { dynamic_dependency() }');
  assert(mutationSourcePaths(tree).includes('src/unused_kernel/fixture.mbt'));
  stageMutationSource({tree, destination});
  assert.equal(readFileSync(join(destination, 'source/src/unused_kernel/fixture.mbt'), 'utf8'),
    bodies.get('src/unused_kernel/fixture.mbt'));
});

test('regular runtime copying binds actual bytes/mode and refuses links or byte overflow', t => {
  const root = temporary(t), source = join(root, 'node'), target = join(root, 'copy/node');
  writeFileSync(source, 'executable'); chmodSync(source, 0o755);
  const budget = {remaining: 10};
  const recorded = copyRegular({source, target, budget});
  assert.equal(recorded.bytes, 10); assert.equal(recorded.mode, 0o755); assert.equal(budget.remaining, 0);
  assert.equal(readFileSync(target, 'utf8'), 'executable');
  assert.throws(() => copyRegular({source, target: join(root, 'oversized'), budget: {remaining: 9}}));
  symlinkSync('node', join(root, 'link'));
  assert.throws(() => copyRegular({source: join(root, 'link'), target: join(root, 'linked-copy'), budget: {remaining: 100}}));
});

test('an internal README link remains a link whose staged target bytes are bound', t => {
  const root = temporary(t), source = join(root, 'moon'), destination = join(root, 'staged');
  mkdirSync(join(source, 'core/lazy_list'), {recursive: true}); writeFileSync(join(source, 'core/README.md'), 'core documentation');
  symlinkSync('../README.md', join(source, 'core/lazy_list/README.md'));
  const budget = {remaining: 100};
  const observation = stageDistribution({source, destination, budget});
  assert(observation.records.some(entry => entry.path === 'core/README.md' && (entry as Extract<typeof entry, {kind: 'file'}>).digest));
  assert.deepEqual(observation.records.find(entry => entry.kind === 'symlink'),
    {path: 'core/lazy_list/README.md', kind: 'symlink', mode: lstatSync(join(source, 'core/lazy_list/README.md')).mode & 0o777, target: '../README.md'});
  assert(lstatSync(join(destination, 'core/lazy_list/README.md')).isSymbolicLink());
  assert.equal(readFileSync(join(destination, 'core/lazy_list/README.md'), 'utf8'), 'core documentation');
});

test('outside, absolute, dangling and cyclic distribution links are not cleared as harmless', t => {
  const root = temporary(t); writeFileSync(join(root, 'outside'), 'must not read');
  for (const [name, target] of [['escape', '../outside'], ['absolute', join(root, 'outside')], ['dangling', 'missing'], ['cycle', 'cycle']]) {
    const source = join(root, name); mkdirSync(source); symlinkSync(target, join(source, name === 'cycle' ? 'cycle' : 'link'));
    assert.throws(() => stageDistribution({source, destination: join(root, `stage-${name}`), budget: {remaining: 100}}));
  }
});

test('entry and byte limits stop distribution staging instead of emitting a complete runtime', t => {
  const root = temporary(t), source = join(root, 'moon'); mkdirSync(source); writeFileSync(join(source, 'binary'), '12345');
  assert.throws(() => stageDistribution({source, destination: join(root, 'entry-limit'), budget: {remaining: 10}, maxEntries: 1}), /bound/u);
  assert.throws(() => stageDistribution({source, destination: join(root, 'byte-limit'), budget: {remaining: 4}}), /oversized/u);
});

test('isolated core build metadata is absent, rather than normalized in the runtime key', t => {
  const root = temporary(t);
  const excludedFiles = ['lib/core/_build/.moon_db', ...['js', 'wasm', 'native']
    .map(target => `lib/core/_build/${target}/release/bundle/all_pkgs.json`)];
  const staged = [];
  for (const owner of ['first', 'second']) {
    const source = join(root, owner), destination = join(root, `stage-${owner}`);
    for (const path of [...excludedFiles, 'bin/moonc', 'lib/core/_build/js/release/bundle/core.core',
      'lib/core/_build/js/release/bundle/array/array.mi', 'lib/core/array/moon.pkg']) {
      mkdirSync(dirname(join(source, path)), {recursive: true});
      writeFileSync(join(source, path), excludedFiles.includes(path) ? `owner-dependent ${owner}` : path);
    }
    staged.push(stageDistribution({source, destination, budget: {remaining: 10000}, excludedFiles}));
    for (const path of excludedFiles) assert.equal(existsSync(join(destination, path)), false, path);
    for (const path of ['bin/moonc', 'lib/core/_build/js/release/bundle/core.core',
      'lib/core/_build/js/release/bundle/array/array.mi', 'lib/core/array/moon.pkg'])
      assert.equal(readFileSync(join(destination, path), 'utf8'), path);
    assert.deepEqual(staged.at(-1)!.excludedFiles, excludedFiles.slice().sort());
  }
  assert.equal(staged[0].digest, staged[1].digest);
  // A real compiler interface change must still change the staged input key.
  const source = join(root, 'second');
  writeFileSync(join(source, 'lib/core/_build/js/release/bundle/array/array.mi'), 'changed compiler interface');
  const changed = stageDistribution({source, destination: join(root, 'changed-interface'),
    budget: {remaining: 10000}, excludedFiles});
  assert.notEqual(changed.digest, staged[0].digest);
});

test('excluded metadata cannot hide a link, directory, traversal or duplicate exclusion', t => {
  const root = temporary(t), path = 'lib/core/_build/.moon_db';
  for (const kind of ['directory', 'link']) {
    const source = join(root, kind); mkdirSync(dirname(join(source, path)), {recursive: true});
    if (kind === 'directory') mkdirSync(join(source, path));
    else { writeFileSync(join(source, 'actual'), 'must not bypass link validation'); symlinkSync('../../../actual', join(source, path)); }
    assert.throws(() => stageDistribution({source, destination: join(root, `stage-${kind}`),
      budget: {remaining: 10000}, excludedFiles: [path]}), /Excluded distribution input must be a regular file/u);
  }
  const source = join(root, 'invalid'); mkdirSync(source);
  for (const excludedFiles of [['../outside'], ['/absolute'], [path, path]])
    assert.throws(() => stageDistribution({source, destination: join(root, `invalid-${excludedFiles.length}`),
      budget: {remaining: 10000}, excludedFiles}), /Invalid distribution exclusions/u);
});

test('loader extraction retains actual standard paths and refuses unknown or missing dependencies', () => {
  const output = 'linux-vdso.so.1 (0x123)\nlibc.so.6 => /lib/x86_64-linux-gnu/libc.so.6 (0x456)\n/lib64/ld-linux-x86-64.so.2 (0x789)\n';
  assert.deepEqual(loaderPaths(output), ['/lib/x86_64-linux-gnu/libc.so.6', '/lib64/ld-linux-x86-64.so.2']);
  for (const value of ['', 'libc.so.6 => not found', '/private/libc (0x123)', '/lib/../outside (0x123)', 'statically linked'])
    assert.throws(() => loaderPaths(value));
});

test('the action uses an immutable image, no host mount/network/secret environment, and fresh tmpfs', () => {
  const args = isolatedRunArguments({imageId: `sha256:${'a'.repeat(64)}`, cidFile: '/owned/container.id', owner: '1:2:3'});
  for (const value of ['--read-only', '--network=none', '--cap-drop=ALL', '--security-opt=no-new-privileges', '--pull=never'])
    assert(args.includes(value));
  assert(!args.includes('--mount') && !args.includes('-v') && !args.includes('--env') && !args.includes('--env-file'));
  assert(args.includes('/workspace:rw,nosuid,nodev,mode=1777'));
  assert.throws(() => isolatedRunArguments({imageId: 'mutable:latest', cidFile: '/owned/container.id'} as Parameters<typeof isolatedRunArguments>[0]));
  const dockerfile = scratchDockerfile(); assert(dockerfile.startsWith('FROM scratch\n'));
  assert.equal(Object.keys(isolatedEnvironment).includes('GITHUB_TOKEN'), false);
  assert(!dockerfile.includes('RUN ') && !dockerfile.includes('apt') && !dockerfile.includes('Lean'));
});

test('the actual image definition rejects changed environment, hooks, volumes, identity and owner', () => {
  const imageId = `sha256:${'a'.repeat(64)}`, owner = '1:2:3';
  const image: {
    Id: string; Os: string; Architecture: string;
    Config: {Labels: Record<string, string>; Env: string[]; User: string; WorkingDir: string;
      Entrypoint: string[]; Cmd: null; Volumes: Record<string, object> | null;
      OnBuild: string[] | null; Healthcheck?: {Test: string[]}};
  } = {Id: imageId, Os: 'linux', Architecture: 'amd64', Config: {
    Labels: {'org.actql.ci.owner': owner}, Env: Object.entries(isolatedEnvironment).map(([name, value]) => `${name}=${value}`),
    User: '1000:1000', WorkingDir: '/workspace', Entrypoint: ['/runtime/node', '/source/proofs/ci-evidence/isolated-mutations.mjs'],
    Cmd: null, Volumes: null, OnBuild: null}};
  assert(checkImageDefinition({image, imageId, owner}));
  const reordered = structuredClone(image); reordered.Config.Env.reverse();
  assert(checkImageDefinition({image: reordered, imageId, owner}));
  for (const alter of [
    (changed: typeof image) => changed.Id = `sha256:${'b'.repeat(64)}`,
    (changed: typeof image) => changed.Config.Labels['org.actql.ci.owner'] = '1:2:4',
    (changed: typeof image) => changed.Config.Env.push('UNREVIEWED=value'),
    (changed: typeof image) => changed.Config.Env.push(changed.Config.Env[0]),
    (changed: typeof image) => changed.Config.Env.pop(),
    (changed: typeof image) => changed.Config.Env[0] = 'HOME=/unreviewed',
    (changed: typeof image) => changed.Config.User = '0:0',
    (changed: typeof image) => changed.Config.Entrypoint = ['/runtime/another-command'],
    (changed: typeof image) => changed.Config.Healthcheck = {Test: ['CMD', '/runtime/another-command']},
    (changed: typeof image) => changed.Config.Volumes = {'/runtime': {}},
    (changed: typeof image) => changed.Config.OnBuild = ['RUN external-command'],
  ]) {
    const changed = structuredClone(image); alter(changed);
    assert.throws(() => checkImageDefinition({image: changed, imageId, owner}));
  }
});

const pristineStem = 'proofs/relation-pipeline/pristine-replay';
const pristineOriginal = `${pristineStem}.mts`;
const pristineRuntime = `${pristineStem}.mjs`;

function pipelineSources() {
  const {tree, bodies} = sources();
  for (const path of [...snapshotFilePaths(() => false), 'src/query_integration/extra.mbt', 'vendor/native/input.h',
    'proofs/relation-chain/input.mjs', 'proofs/relation-capacity/input.mjs',
    pristineOriginal,
    'scripts/native-cxx-link-driver.sh', 'scripts/ar', 'docs/spec/execution.md',
    'package.json', 'package-lock.json', 'moon.mod', pipelineChild,
    'src/query_integration/relation_pipeline_batch_wbtest.mbt', '_build/dirty.js']) {
    bodies.set(path, path); tree.entries.set(path, {kind: 'blob', mode: '100644'});
  }
  for (const path of [...scratchCompilerConfigs, 'package-lock.json']) {
    tree.entries.set(path, {kind: 'blob', mode: '100644'});
    bodies.set(path, readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8'));
  }
  bodies.set(pristineOriginal, 'const selected: number = 17; console.log(selected);\n');
  return {tree, bodies};
}

test('the fixed JS campaign stages its full source cohort with a distinct immutable local entrypoint', t => {
  const {tree, bodies} = pipelineSources(), destination = temporary(t);
  bodies.set(pipelineFixedJsChild, 'fixed campaign child');
  tree.entries.set(pipelineFixedJsChild, {kind:'blob',mode:'100644'});
  const paths = pipelineFixedJsSourcePaths(tree);
  assert(paths.includes(pipelineFixedJsChild)); assert(!paths.includes(pipelineChild));
  assert(paths.includes('src/query_integration/extra.mbt'));
  assert(!paths.includes('src/query_integration/relation_pipeline_batch_wbtest.mbt'));
  assert(!paths.includes('_build/dirty.js'));
  stagePipelineFixedJsSource({tree,destination});
  assert.equal(readFileSync(join(destination,'source',pipelineFixedJsChild),'utf8'),'fixed campaign child');
  const args = localIsolatedRunArguments({imageId:`sha256:${'a'.repeat(64)}`,cidFile:'/owned/container.id',
    owner:`local-${'a'.repeat(32)}`,profile:'pipeline-fixed-js'});
  assert.equal(args.at(-1),`/source/${pipelineFixedJsChild}`);
  assert(!args.includes('--mount') && args.includes('--network=none'));
});

test('pipeline staging keeps the wide snapshot, supporting runner inputs, exact modes and no generated fixture', t => {
  const {tree, bodies} = pipelineSources(), destination = temporary(t);
  tree.entries.get('scripts/ar')!.mode = '100755';
  const paths = pipelinePristineSourcePaths(tree);
  assert(paths.includes('src/unused_kernel/fixture.mbt'));
  assert(paths.includes(pipelineChild));
  assert(!paths.includes('_build/dirty.js'));
  assert(!paths.includes('src/query_integration/relation_pipeline_batch_wbtest.mbt'));
  assert(!paths.includes('unrelated/private.txt'));
  const staged = stagePipelinePristineSource({tree, destination});
  assert.equal(staged.files.length, paths.length + 2);
  const derived = join(destination, 'source', pristineRuntime);
  assert.equal(execFileSync(process.execPath, [derived], {encoding: 'utf8'}), '17\n');
  assert(staged.files.some(file => file.path === `source/${pristineStem}.d.mts`));
  for (const path of paths) assert.equal(readFileSync(join(destination, 'source', path), 'utf8'), bodies.get(path));
  assert.equal(lstatSync(join(destination, 'source/scripts/ar')).mode & 0o777, 0o755);
  assert.throws(() => stagePipelinePristineSource({tree, destination}), /EEXIST/u);
});

test('pipeline staging refuses incomplete roots, linked sources, unsafe paths and bounded overflow', t => {
  for (const change of [
    (tree: FixtureTree) => tree.entries.delete(pristineOriginal),
    (tree: FixtureTree) => tree.entries.set(pristineRuntime, {kind: 'blob', mode: '100644'}),
    (tree: FixtureTree) => tree.entries.delete('vendor/native/input.h'),
    (tree: FixtureTree) => tree.entries.get('src/unused_kernel/fixture.mbt')!.mode = '120000',
    (tree: FixtureTree) => tree.entries.set('src/../outside', {kind: 'blob', mode: '100644'}),
  ]) {
    const {tree} = pipelineSources(); change(tree); assert.throws(() => pipelinePristineSourcePaths(tree));
  }
  const {tree} = pipelineSources();
  assert.throws(() => stagePipelinePristineSource({tree, destination: temporary(t), maxBytes: 1}), /bounded size/u);
});

test('typed pristine staging derives just its scratch runtime from the exact selected originals', t => {
  const {tree, bodies} = pipelineSources(), destination = temporary(t);
  tree.entries.delete(scratchRuntime);
  bodies.delete(scratchRuntime);
  for (const path of [...scratchCompilerConfigs, 'package-lock.json', scratchOriginal]) {
    tree.entries.set(path, {kind: 'blob', mode: '100644'});
    bodies.set(path, readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8'));
  }
  // The fixture deliberately selects a different authored body at the same
  // path, so a copied or stale working .mjs cannot satisfy the expectation.
  bodies.set(scratchOriginal, 'export const selected: number = 17;\n');
  const paths = pipelinePristineSourcePaths(tree);
  assert(paths.includes(scratchOriginal) && !paths.includes(scratchRuntime));
  const staged = stagePipelinePristineSource({tree, destination});
  const bytes = readFileSync(join(destination, 'source', scratchRuntime), 'utf8');
  assert.equal(bytes, 'export const selected = 17;\n');
  assert.equal(staged.files.length, paths.length + 3);
  assert.equal(readFileSync(join(destination, 'source', scratchOriginal), 'utf8'), bodies.get(scratchOriginal));
  tree.entries.set(scratchRuntime, {kind: 'blob', mode: '100644'});
  assert.throws(() => pipelinePristineSourcePaths(tree), /Ambiguous authored pipeline scratch input/u);
});

test('typed Node Resource bridge is derived and checked for Session and both Pipeline profiles', t => {
  for (const [profile, select, stage] of [
    ['session', mutationSourcePaths, stageMutationSource],
    ['pipeline-pristine', pipelinePristineSourcePaths, stagePipelinePristineSource],
    ['pipeline-fixed-js', pipelineFixedJsSourcePaths, stagePipelineFixedJsSource],
  ] as const) {
    const {tree, bodies} = pipelineSources(), destination = temporary(t);
    tree.entries.delete(resourceRuntime);
    bodies.delete(resourceRuntime);
    for (const path of [...scratchCompilerConfigs, 'package-lock.json', resourceOriginal]) {
      tree.entries.set(path, {kind: 'blob', mode: '100644'});
      bodies.set(path, readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8'));
    }
    bodies.set(resourceOriginal, "'use strict';\nexport = 17 as number;\n");
    bodies.set(pipelineFixedJsChild, 'fixed campaign child');
    tree.entries.set(pipelineFixedJsChild, {kind: 'blob', mode: '100644'});
    assert(select(tree).includes(resourceOriginal) && !select(tree).includes(resourceRuntime));
    const staged = stage({tree, destination});
    const root = join(destination, 'source'), stagedRuntime = join(root, resourceRuntime);
    const original = "'use strict';\nmodule.exports = 17;\n";
    assert.equal(readFileSync(stagedRuntime, 'utf8'), original);
    assert.equal(staged.files.filter(file => file.path === `source/${resourceRuntime}`).length, 1);
    assert.equal(snapshotFromGit(tree, profile).sources[resourceRuntime], hash(original));
    assert.deepEqual(checkMutationCheckout({root, tree, profile}), snapshotFromGit(tree, profile));
    writeFileSync(stagedRuntime, "'use strict';\nmodule.exports = 18;\n");
    assert.throws(() => checkMutationCheckout({root, tree, profile}), /bytes differ/u);
    tree.entries.set(resourceRuntime, {kind: 'blob', mode: '100644'});
    assert.throws(() => select(tree), /Ambiguous authored Node Resource bridge/u);
  }
});

test('each isolated profile derives its child from the selected Git source', t => {
  for (const [child, select, stage] of [
    ['proofs/ci-evidence/isolated-mutations.mjs', mutationSourcePaths, stageMutationSource],
    [pipelineChild, pipelinePristineSourcePaths, stagePipelinePristineSource],
    [pipelineFixedJsChild, pipelineFixedJsSourcePaths, stagePipelineFixedJsSource],
  ] as const) {
    const {tree, bodies} = pipelineSources();
    const original = child.replace(/\.mjs$/u, '.mts');
    tree.entries.delete(child);
    bodies.delete(child);
    tree.entries.set(original, {kind: 'blob', mode: '100644'});
    bodies.set(original, 'export const selected: number = 19;\n');
    const selected = select(tree);
    assert(selected.includes(original));
    assert(!selected.includes(child));
    const destination = temporary(t);
    const staged = stage({tree, destination});
    assert.equal(staged.files.filter(file => file.path === `source/${child}`).length, 1);
    assert.equal(readFileSync(join(destination, 'source', child), 'utf8'), 'export const selected = 19;\n');
    tree.entries.set(child, {kind: 'blob', mode: '100644'});
    assert.throws(() => select(tree), /Ambiguous authored (?:proof evidence input|isolated child)/u);
  }
});

test('the staged fixed JS replay can load its actual mutation and scratch dependencies', async t => {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  const sha = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: root, encoding: 'utf8'}).trim();
  const tree = gitTree(root, sha), destination = temporary(t);
  const staged = stagePipelineFixedJsSource({tree, destination});
  assert.equal(staged.files.filter(file => file.path === `source/${scratchRuntime}`).length, 1);
  assert(!pipelineFixedJsSourcePaths(tree).includes(scratchRuntime));
  const stagedRoot = join(destination, 'source');
  const checked = checkMutationCheckout({root: stagedRoot, tree, profile: 'pipeline-fixed-js'});
  const authored = new Set(pipelineFixedJsSourcePaths(tree));
  for (const name of [
    'proof-parts', 'execution-names', 'execution-names.test', 'workspaces', 'workspaces.test', 'fixtures/execution-driver',
    'execute', 'execute.test', 'execution-original', 'executor-close.test', 'fixture', 'fixture.test', 'inventory',
  ]) {
    const stem = `proofs/relation-pipeline/${name}`;
    assert(authored.has(stem + '.mts'));
    for (const path of [stem + '.mjs', stem + '.d.mts']) {
      assert(!authored.has(path));
      const installed = readFileSync(join(stagedRoot, path));
      assert.deepEqual(installed, readFileSync(join(root, path)));
      assert.equal(checked.sources[path], hash(installed));
      assert.equal(staged.files.filter(file => file.path === `source/${path}`).length, 1);
    }
  }
  const source = join(destination, 'source/proofs/relation-pipeline');
  const replay = await import(pathToFileURL(join(source, 'fixed-js-replay.mjs')).href);
  // Import the dynamically loaded entry without running its mutation campaign.
  const mutation = await import(pathToFileURL(join(source, 'mutations.mjs')).href);
  assert.equal(typeof replay.replayFixedJs, 'function');
  assert.equal(typeof mutation.runMutations, 'function');
});
