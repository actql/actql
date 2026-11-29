import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {readCatalog, compareCatalogs} from './actions.mjs';
import {actionInputs, compareInputs, packageImports, sharedFiles, mutationSnapshotExtras, mutationPackages, mutationSourceInputs, pipelineInventoryBoundary, typescriptPreparationInputs, hash, type SourceTree} from './inputs.mjs';
import {mutationContracts} from './mutation-inventory.mjs';
import {reviewedPackageConfiguration, reviewedPackageConfigurations, packageConfigurationReview,
  packageConfigurationReviewFor, foreignLibraryConfigurationReview, currentPackageConfigurationReviewFor} from './package-configurations.mjs';

const catalog = readCatalog();
const runtime = {profile: 'controlled-test-runtime', components: {node: '1'.repeat(64)}, unresolved: []};
type Files = Map<string, string>;
const base: Files = new Map([
  ...sharedFiles.filter(path => ![pipelineInventoryBoundary, ...pipelineInventoryBoundary.dependencies]
    .some(entry => entry.path === path)).map(path => [path, path] as const),
  ['scripts/ci-core-partitions.mjs', 'legacy CI partitions'],
  ...[pipelineInventoryBoundary.authoredPath, ...typescriptPreparationInputs,
    ...pipelineInventoryBoundary.dependencies.map(entry => entry.authoredPath)]
    .map(path => [path, readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8')] as const),
  ['proofs/ci-evidence/actions.mjs', 'actions'], ['proofs/ci-evidence/inputs.mjs', 'inputs'],
  ['proofs/bounded-session/action-inputs.mjs', 'encoder'], ['toolchain.json', '{}'], ['moon.mod', 'module'],
  ['scripts/setup-moonbit.mjs', 'setup'], ['.github/actions/setup-toolchain/action.yml', 'setup'],
  ['src/bounded_execution/moon.pkg', 'supported_targets = "+js+wasm+native"'],
  ['src/bounded_execution/session.mbt', 'Session source'],
  ['src/bounded_execution/session_contract_wbtest.mbt', 'independent Session oracle'],
  ...['check.mjs', 'Session.lean', 'Claims.lean', 'lean-toolchain', 'setup-lean.mjs'].map(name => [`proofs/bounded-session/${name}`, name] as const),
]);
function originalText(files: Files, path: string) {
  const content = files.get(path);
  assert.ok(content !== undefined, `Missing test source: ${path}`);
  return content;
}
function tree(files = base, modes: Readonly<Record<string, string>> = {}): SourceTree {
  return {entries: new Map([...files].map(([path]) => [path, {mode: modes[path] ?? '100644', kind: 'blob'}])),
    read: path => Buffer.from(originalText(files, path))};
}
function actionById(id: string) {
  const original = catalog.actions.find(value => value.id === id);
  assert.ok(original, `Missing test action: ${id}`);
  return original;
}
const action = actionById('session-js');
const inventory = (files = base, revision = 'a'.repeat(40), selected = action, modes: Readonly<Record<string, string>> = {}) =>
  actionInputs({tree: tree(files, modes), revision, action: selected, runtime});

test('unrelated source and provenance changes preserve a closed Session input identity', () => {
  const files = new Map(base); files.set('src/unrelated/new.mbt', 'new operation');
  const old = inventory(), candidate = inventory(files, 'b'.repeat(40));
  assert.equal(compareInputs(old, candidate).eligible, true);
  assert.equal(old.key, candidate.key);
});

test('migrated tooling binds Git-authored TypeScript, its compiler inputs and no emitted aliases', () => {
  const files = new Map(base);
  const moved = ['scripts/test-execution', 'scripts/packed-query-evidence', 'scripts/ci-artifact-reader',
    'scripts/ci-main-base', 'scripts/ci-targets', 'scripts/setup-moonbit', 'scripts/moonbit-installation',
    'proofs/ci-evidence/mutation-inventory', 'proofs/ci-evidence/package-configurations',
    'proofs/ci-evidence/inputs', 'proofs/ci-evidence/actions', 'proofs/ci-evidence/check',
    'proofs/ci-evidence/transport', 'proofs/ci-evidence/acquisition',
    'proofs/ci-evidence/mutation-observation', 'proofs/bounded-session/action-inputs'];
  const extra = ['scripts/test-execution-reporter.mts', 'scripts/ci-core-partitions.mts',
    'tsconfig.base.json', 'tsconfig.tooling.json', 'scripts/typescript-executable-modes.mts'];
  for (const stem of moved) {
    files.delete(stem + '.mjs');
    files.set(stem + '.mts', stem + ' original typed source');
  }
  for (const path of extra) files.set(path, path + ' original');
  files.delete('scripts/ci-core-partitions.mjs');
  const typed = inventory(files);
  const paths = new Set(typed.inputs.files.map(member => member.path));
  assert.deepEqual(typed.unresolved, []);
  assert(moved.every(stem => paths.has(stem + '.mts') && !paths.has(stem + '.mjs')));
  assert(extra.every(path => paths.has(path)));
  assert(!inventory().inputs.files.some(member => member.path === 'scripts/ci-core-partitions.mjs'));
  assert.equal(compareInputs(inventory(), typed).eligible, false, 'A legacy key is unchanged, never equivalent to the migration');
  for (const path of [...moved.map(stem => stem + '.mts'), ...extra, 'package-lock.json']) {
    const changed = new Map(files); changed.set(path, 'independent mutation');
    assert.equal(compareInputs(typed, inventory(changed)).eligible, false, path);
  }
  for (const path of ['tsconfig.tooling.json', 'scripts/test-execution-reporter.mts', 'scripts/ci-core-partitions.mts']) {
    const missing = new Map(files); missing.delete(path);
    assert(inventory(missing).unresolved.includes(`missing source input: ${path}`));
  }
  for (const path of ['scripts/ci-artifact-reader.mjs', 'scripts/ci-targets.mjs',
    'scripts/setup-moonbit.mjs', 'scripts/moonbit-installation.mjs',
    'proofs/ci-evidence/mutation-inventory.mjs', 'proofs/ci-evidence/package-configurations.mjs',
    'proofs/ci-evidence/actions.mjs', 'proofs/ci-evidence/check.mjs', 'proofs/ci-evidence/transport.mjs',
    'proofs/ci-evidence/acquisition.mjs', 'proofs/ci-evidence/mutation-observation.mjs']) {
    const ambiguous = new Map(files); ambiguous.set(path, 'tracked duplicate');
    assert(inventory(ambiguous).unresolved.includes(`ambiguous authored tooling input: ${path}`));
    assert.equal(compareInputs(typed, inventory(ambiguous)).eligible, false);
  }
});

test('separate pipeline consumers and membership do not invalidate Session inputs', () => {
  const files = new Map(base); files.set('proofs/relation-pipeline/execution-original.mjs', 'reviewed shared consumer');
  const original = inventory(files);
  files.set('proofs/relation-pipeline/execution-original.mjs', 'changed consumer');
  assert.equal(compareInputs(original, inventory(files)).eligible, true);
  files.set('proofs/relation-pipeline/execution-original.mjs', 'reviewed shared consumer');
  files.set('proofs/relation-pipeline/new-import.mjs', 'new module');
  assert.equal(compareInputs(original, inventory(files)).eligible, true);
  files.delete('proofs/relation-pipeline/execution-original.mjs');
  assert.equal(compareInputs(original, inventory(files)).eligible, true);
});

test('remaining evaluated pipeline inventory bytes and new imports stay bound and open until reviewed', () => {
  const original = inventory();
  const {path, authoredPath} = pipelineInventoryBoundary;
  assert(original.inputs.files.some(file => file.path === authoredPath));
  assert(!original.inputs.files.some(file => file.path === path));
  for (const change of [
    (files: Files) => files.set(authoredPath, files.get(authoredPath) + '\nimport "./new-reader.mjs";\n'),
    (files: Files) => files.set(authoredPath, files.get(authoredPath) + '\nreadFileSync("external-input");\n'),
    (files: Files) => files.delete(authoredPath),
    (files: Files) => files.set('proofs/relation-pipeline/inventory.d.mts', 'unregistered tracked declaration'),
  ]) {
    const files = new Map(base); change(files);
    const observed = inventory(files);
    assert(observed.unresolved.includes('unreviewed pipeline inventory import/effect boundary'));
    assert.equal(compareInputs(original, observed).eligible, false);
  }
  const ambiguous = new Map(base).set(path, 'competing tracked runtime');
  assert(inventory(ambiguous).unresolved.includes(`ambiguous authored tooling input: ${path}`));
  assert.equal(compareInputs(original, inventory(base, 'b'.repeat(40), action,
    {[authoredPath]: '100755'})).eligible, false);
});

test('the reviewed transitive helper is bound; new imports, effects, missing bytes and modes remain open', () => {
  const [{path: runtimePath, authoredPath: path}] = pipelineInventoryBoundary.dependencies;
  const original = inventory();
  assert.deepEqual(original.unresolved, []);
  assert(original.inputs.files.some(entry => entry.path === path));
  for (const change of [
    (files: Files) => files.set(path, files.get(path) + '\nimport "./unreviewed-extension.mjs";\n'),
    (files: Files) => files.set(path, files.get(path) + '\nspawnSync("unreviewed-process");\n'),
    (files: Files) => files.delete(path),
    (files: Files) => files.set(path.slice(0, -4) + '.d.mts', 'competing tracked declaration'),
  ]) {
    const files = new Map(base); change(files);
    const observed = inventory(files);
    assert(observed.unresolved.includes('unreviewed pipeline inventory import/effect boundary'));
    assert.equal(compareInputs(original, observed).eligible, false);
  }
  const ambiguous = inventory(new Map(base).set(runtimePath, 'competing tracked runtime'));
  assert(ambiguous.unresolved.includes(`ambiguous authored tooling input: ${runtimePath}`));
  assert.equal(compareInputs(original, ambiguous).eligible, false);
  const changedMode = inventory(base, 'b'.repeat(40), action, {[path]: '100755'});
  assert(changedMode.unresolved.includes('unreviewed pipeline inventory import/effect boundary'));
  assert.equal(compareInputs(original, changedMode).eligible, false);
});

for (const [label, mutate] of [
  ['source bytes', (files: Files) => files.set('src/bounded_execution/session.mbt', 'changed body')],
  ['oracle bytes', (files: Files) => files.set('src/bounded_execution/session_contract_wbtest.mbt', 'changed expectation')],
  ['added package member', (files: Files) => files.set('src/bounded_execution/new.mbt', 'new kernel')],
  ['deleted package member', (files: Files) => files.delete('src/bounded_execution/session_contract_wbtest.mbt')],
  ['renamed package member', (files: Files) => {files.set('src/bounded_execution/renamed.mbt', originalText(files, 'src/bounded_execution/session.mbt')); files.delete('src/bounded_execution/session.mbt');}],
] as const) test(`${label} invalidates the Session leaf`, () => {
  const files = new Map(base); mutate(files);
  assert.equal(compareInputs(inventory(), inventory(files)).eligible, false);
});

test('same import graph does not hide changed transitive dependency bytes', () => {
  const files = new Map(base);
  files.set('src/bounded_execution/moon.pkg', 'import { "actql/actql/child" @child, }');
  files.set('src/child/moon.pkg', ''); files.set('src/child/value.mbt', 'one');
  const original = inventory(files);
  files.set('src/child/value.mbt', 'two');
  assert.equal(compareInputs(original, inventory(files)).eligible, false);
});

test('unknown import/configuration affects the package leaf, without invalidating the separate model', () => {
  const files = new Map(base); files.set('src/bounded_execution/moon.pkg', 'options(pre_build: { "command": "external" })');
  assert(inventory(files).unresolved.length > 0);
  const model = actionById('model');
  assert.equal(compareInputs(inventory(base, 'a'.repeat(40), model), inventory(files, 'b'.repeat(40), model)).eligible, true);
});

test('mode, runtime, target and minimum-obligation changes invalidate identity', () => {
  assert.equal(compareInputs(inventory(), inventory(base, 'a'.repeat(40), action, {'src/bounded_execution/session.mbt': '100755'})).eligible, false);
  for (const selected of [{...action, target: 'native' as const}, {...action, minimumUnits: 2}])
    assert.equal(compareInputs(inventory(), inventory(base, 'a'.repeat(40), selected)).eligible, false);
  const changed = actionInputs({tree: tree(), revision: 'a'.repeat(40), action, runtime: {...runtime, components: {node: '2'.repeat(64)}}});
  assert.equal(compareInputs(inventory(), changed).eligible, false);
});

test('a new registration retains existing required obligations; deleting one is rejected', () => {
  const changed = structuredClone(catalog);
  changed.actions.push({...action, id: 'additional-session-js'});
  assert.deepEqual(compareCatalogs(catalog, changed).changed, ['additional-session-js']);
  const removed = structuredClone(catalog); removed.actions = removed.actions.filter(value => value.id !== 'nest-kernel-js');
  assert.throws(() => compareCatalogs(catalog, removed), /Removed required action/u);
});

test('Bridge model and connection bind their proof closure, additions, modes and missing prerequisites', () => {
  const files = new Map(base);
  const proofFiles = ['Composition.lean', 'CompositionClaims.lean', 'Events.lean', 'Claims.lean', 'lean-toolchain', 'check.mjs'];
  for (const file of proofFiles) files.set(`proofs/events-bridge/${file}`, file);
  files.set('src/query_integration/moon.pkg', 'import { "actql/actql/bounded_execution" } for "wbtest"');
  files.set('src/query_integration/events_bridge_evidence_wbtest.mbt', 'independent ordered nullable expectations');
  for (const id of ['events-model', 'events-connection-js']) {
    const selected = catalog.actions.find(value => value.id === id);
    const original = inventory(files, 'a'.repeat(40), selected);
    assert.deepEqual(original.unresolved, []);
    assert(proofFiles.every(file => original.inputs.files.some(entry => entry.path === `proofs/events-bridge/${file}`)));
    for (const [path, value] of [['proofs/events-bridge/Claims.lean', 'weakened type'],
      ['proofs/events-bridge/new.lean', 'new dependency']]) {
      const changed = new Map(files); changed.set(path, value);
      assert.equal(compareInputs(original, inventory(changed, 'b'.repeat(40), selected)).eligible, false);
    }
    const changed = new Map(files); changed.delete('proofs/events-bridge/Claims.lean');
    assert(inventory(changed, 'b'.repeat(40), selected).unresolved.includes('missing source input: proofs/events-bridge/Claims.lean'));
    assert.equal(compareInputs(original, inventory(files, 'b'.repeat(40), selected,
      {'proofs/events-bridge/Claims.lean': '100755'})).eligible, false);
  }
});

test('literal normal, test and whitebox imports are tracked; arbitrary expressions are not guessed', () => {
  assert.deepEqual(packageImports('import { "actql/actql/a" @a } import { "moonbitlang/core/json" } for "wbtest"').imports,
    ['actql/actql/a', 'moonbitlang/core/json']);
  assert.throws(() => packageImports('import { dynamic_dependency() }'), /unknown package import/u);
});

test('reviewed native-only configuration requires its independent path/bytes/toolchain and JS target', () => {
  const [path, digest] = Object.entries(reviewedPackageConfigurations)[0];
  const request = {path, digest, target: 'js', toolchainDigest: packageConfigurationReview.toolchainDigest};
  assert(reviewedPackageConfiguration(request));
  for (const changed of [
    {...request, path: 'src/unreviewed/moon.pkg'},
    {...request, digest: 'f'.repeat(64)},
    {...request, target: 'native'},
    {...request, target: 'wasm'},
    {...request, toolchainDigest: 'f'.repeat(64)},
  ]) assert.equal(reviewedPackageConfiguration(changed), false);
  // Even at a reviewed path, source is read independently; a copied descriptor
  // or a changed pre-build option does not inherit the reviewed digest.
  const files = new Map(base);
  files.set(path, 'options(pre_build: { "command": "unreviewed" })');
  const selected = {...action, package: path.slice(0, -'/moon.pkg'.length)};
  const observed = inventory(files, 'a'.repeat(40), selected);
  assert(observed.unresolved.some(reason => reason.endsWith(path)));
  assert.deepEqual(observed.inputs.packageConfigurations, []);
  assert(observed.inputs.files.some(file => file.path === path));
});

test('the exact JS foreign library binds imports and source bytes under its separate review', () => {
  const path = 'src/connectors_builtin_node/moon.pkg';
  const source = readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
  const files = new Map(base);
  files.set('toolchain.json', readFileSync(new URL('../../toolchain.json', import.meta.url), 'utf8'));
  files.set(path, source);
  files.set('src/connectors_builtin_node/bridge.mbt', 'original foreign source');
  for (const dependency of packageImports(source).imports) if (dependency.startsWith('actql/actql/')) {
    const directory = `src/${dependency.slice('actql/actql/'.length)}`;
    files.set(`${directory}/moon.pkg`, 'supported_targets = "js"');
    files.set(`${directory}/source.mbt`, 'original literal dependency');
  }
  const selected = {...action, package: 'src/connectors_builtin_node'};
  const original = inventory(files, 'a'.repeat(40), selected);
  assert.deepEqual(original.unresolved, []);
  assert.equal(original.inputs.packageConfigurations.find(entry => entry.path === path)?.review.rule,
    'literal-js-foreign-library-with-bound-source-membership');
  assert.equal(packageImports(source).unknown, 'Unreviewed package configuration',
    'The generic parser must not accept arbitrary package kinds');
  for (const dependency of packageImports(source).imports) if (dependency.startsWith('actql/actql/'))
    assert(original.inputs.files.some(entry => entry.path === `src/${dependency.slice('actql/actql/'.length)}/source.mbt`));
  const changed = new Map(files);
  changed.set('src/connectors_builtin_node/bridge.mbt', 'changed foreign source');
  assert.equal(compareInputs(original, inventory(changed, 'b'.repeat(40), selected)).eligible, false);
  changed.set(path, source + '\noptions(pre_build: { "command": "unreviewed" })\n');
  const unreviewed = inventory(changed, 'b'.repeat(40), selected);
  assert(unreviewed.unresolved.includes(`Unreviewed package configuration: ${path}`));
  assert.deepEqual(unreviewed.inputs.packageConfigurations, []);
  const request = {path, digest: hash(source), target: 'js', toolchainDigest: packageConfigurationReview.toolchainDigest};
  assert.deepEqual(packageConfigurationReviewFor(request), currentPackageConfigurationReviewFor(request));
  const review = packageConfigurationReviewFor(request);
  assert.ok(review);
  assert.equal(review.rule, foreignLibraryConfigurationReview.rule);
  for (const wrong of [{...request, target: 'native'}, {...request, target: 'wasm'},
    {...request, toolchainDigest: 'f'.repeat(64)}, {...request, path: 'src/other/moon.pkg'},
    {...request, digest: 'f'.repeat(64)}]) assert.equal(packageConfigurationReviewFor(wrong), null);
});

test('literal formatter exclusions remain bound; dynamic configuration stays open', () => {
  assert.equal(packageImports('formatter(ignore: [ "fixture.generated_wbtest.mbt", ])').unknown, null);
  assert.throws(() => packageImports('formatter(ignore: [ discover_files() ])'), /formatter ignore/u);
  assert(packageImports('formatter(ignore: [ "fixture.mbt" ], build: "external")').unknown);
  const changed = new Map(base);
  changed.set('src/bounded_execution/moon.pkg', 'formatter(ignore: [ "session_contract_wbtest.mbt" ])');
  assert.equal(inventory(changed).unresolved.length, 0);
  assert.equal(compareInputs(inventory(), inventory(changed)).eligible, false);
});

test('mutation input identity follows the physically staged package cohort and retains audit inputs', () => {
  const selected = actionById('mutations-js'), files = new Map(base);
  for (const path of mutationSnapshotExtras) if (!files.has(path)) files.set(path, 'independent audit');
  files.set('proofs/bounded-session/mutations.mjs', 'original mutation executor');
  files.set('proofs/bounded-session/evidence.mjs', 'original snapshot');
  files.set('src/connectors/local/moon.pkg', ''); files.set('src/query_integration/moon.pkg', '');
  const original = inventory(files, 'a'.repeat(40), selected);
  assert.equal(original.unresolved.length, 0);
  const unrelated = new Map(files); unrelated.set('src/unrelated/new.mbt', 'absent from isolated image');
  assert.equal(compareInputs(original, inventory(unrelated, 'b'.repeat(40), selected)).eligible, true);
  for (const change of [
    (map: Files) => map.set('src/connectors/local/new.mbt', 'physically staged package member'),
    (map: Files) => map.set(mutationSnapshotExtras[2], 'changed audit'),
    (map: Files) => map.delete(mutationSnapshotExtras[3]),
    (map: Files) => map.delete('proofs/bounded-session/mutations.mjs'),
  ]) {
    const changed = new Map(files); change(changed);
    assert.equal(compareInputs(original, inventory(changed, 'b'.repeat(40), selected)).eligible, false);
  }
});

test('the ordinary mutation Resource bridge keys the selected original and compiler inputs', () => {
  const selected = actionById('mutations-js');
  const files = new Map(base);
  for (const path of mutationSnapshotExtras) if (!files.has(path)) files.set(path,'independent input');
  files.set('proofs/bounded-session/mutations.mjs','original mutation executor');
  files.set('src/connectors/local/moon.pkg','');
  files.set('src/query_integration/moon.pkg','');
  const path = 'adapters/host-node/ordinary-node-resource-runtime.cjs';
  const original = inventory(files,'a'.repeat(40),selected);
  assert.equal(original.unresolved.length,0);
  assert(original.inputs.files.some(entry => entry.path === path && entry.digest === hash(originalText(files, path))));
  for (const change of [(copy: Files) => copy.set(path,'changed original CJS'),(copy: Files) => copy.delete(path)]) {
    const changed = new Map(files);change(changed);
    assert.equal(compareInputs(original,inventory(changed,'b'.repeat(40),selected)).eligible,false);
  }
  assert.equal(compareInputs(original,inventory(files,'b'.repeat(40),selected,{[path]:'100755'})).eligible,false);

  const authored = path.replace(/\.cjs$/u, '.cts');
  const compiler = ['tsconfig.base.json', 'tsconfig.tooling.json', 'package-lock.json'];
  const typed = new Map(files);
  typed.delete(path);
  for (const member of [authored, ...compiler]) typed.set(member, `original ${member}`);
  const migrated = inventory(typed,'b'.repeat(40),selected);
  assert.deepEqual(migrated.unresolved, []);
  assert(!migrated.inputs.files.some(entry => entry.path === path));
  for (const member of [authored, ...compiler])
    assert(migrated.inputs.files.some(entry => entry.path === member && entry.digest === hash(originalText(typed, member))));
  assert.equal(compareInputs(original, migrated).eligible, false);
  for (const member of compiler) {
    const missing = new Map(typed); missing.delete(member);
    assert.equal(compareInputs(migrated, inventory(missing,'c'.repeat(40),selected)).eligible, false);
  }
  typed.set(path, 'ambiguous tracked runtime');
  assert(inventory(typed,'c'.repeat(40),selected).unresolved.includes('ambiguous authored Node Resource bridge'));
});

test('mutation roots match the actual thirteen registered test suites', () => {
  const actual = [...new Set(Object.values(mutationContracts).map(entry => entry.suite.endsWith('.mbt') ?
    entry.suite.slice(0, entry.suite.lastIndexOf('/')) : entry.suite))].sort();
  assert.deepEqual(actual, mutationPackages.slice().sort());
});

test('a changed transitive test import expands the physical cohort and invalidates the mutation key', () => {
  const selected = actionById('mutations-js'), files = new Map(base);
  for (const path of mutationSnapshotExtras) if (!files.has(path)) files.set(path, 'audit');
  files.set('proofs/bounded-session/mutations.mjs', 'executor');
  files.set('src/connectors/local/moon.pkg', ''); files.set('src/query_integration/moon.pkg', '');
  files.set('src/new_dependency/moon.pkg', ''); files.set('src/new_dependency/value.mbt', 'value');
  const before = inventory(files, 'a'.repeat(40), selected);
  assert(!mutationSourceInputs(tree(files)).paths.includes('src/new_dependency/value.mbt'));
  files.set('src/query_integration/moon.pkg', 'import { "actql/actql/new_dependency" } for "wbtest"');
  assert(mutationSourceInputs(tree(files)).paths.includes('src/new_dependency/value.mbt'));
  assert.equal(compareInputs(before, inventory(files, 'b'.repeat(40), selected)).eligible, false);
  const imported = inventory(files, 'b'.repeat(40), selected);
  files.set('src/new_dependency/value.mbt', 'changed');
  assert.equal(compareInputs(imported, inventory(files, 'c'.repeat(40), selected)).eligible, false);
});

test('unknown mutation dependency configuration preserves broad sources and explicit refusal reasons', () => {
  const files = new Map(base);
  files.set('src/connectors/local/moon.pkg', '');
  files.set('src/query_integration/moon.pkg', 'options(pre_build: dynamic_command())');
  files.set('src/unrelated/value.mbt', 'conservative source');
  const selected = mutationSourceInputs(tree(files));
  assert(selected.paths.includes('src/unrelated/value.mbt'));
  assert(selected.unresolved.length > 0);
  assert(selected.directories.some(entry => entry.path === 'src/**'));
});

test('the evaluated Bridge scope observer is bound even for shared Session consumers', () => {
  const path = 'proofs/events-bridge/observations.mjs';
  assert(sharedFiles.includes(path));
  const original = inventory();
  const changed = new Map(base); changed.set(path, 'changed observer or new dynamic read');
  assert.equal(compareInputs(original, inventory(changed)).eligible, false);
  changed.delete(path);
  assert(inventory(changed).unresolved.includes(`missing source input: ${path}`));
});

test('Events binds the original checker and observer for the selected Git tree', () => {
  const directory = 'proofs/events-bridge';
  const executor = `${directory}/check.mjs`;
  const observer = `${directory}/observations.mjs`;
  const files = new Map(base);
  for (const name of ['Composition.lean', 'CompositionClaims.lean', 'Events.lean',
    'Claims.lean', 'lean-toolchain', 'check.mjs']) files.set(`${directory}/${name}`, name);
  const selected = actionById('events-model');
  const legacy = inventory(files, undefined, selected);
  assert.deepEqual(legacy.unresolved, []);
  assert(legacy.inputs.files.some(member => member.path === executor));
  assert(legacy.inputs.files.some(member => member.path === observer));
  for (const runtime of [executor, observer]) {
    files.delete(runtime);
    files.set(runtime.replace(/mjs$/, 'mts'), 'authored TypeScript');
  }
  const current = inventory(files, undefined, selected);
  const paths = current.inputs.files.map(member => member.path);
  assert.deepEqual(current.unresolved, []);
  assert(paths.includes(`${directory}/check.mts`) && paths.includes(`${directory}/observations.mts`));
  assert(!paths.includes(executor) && !paths.includes(observer));
  assert.deepEqual(current.inputs.action, legacy.inputs.action);
  assert.equal(compareInputs(legacy, current).eligible, false);
  const duplicate = new Map(files).set(executor, 'unexpected second original');
  assert(inventory(duplicate, undefined, selected).unresolved.includes(`ambiguous authored tooling input: ${executor}`));
  const edited = new Map(files).set(`${directory}/check.mts`, 'changed original');
  assert.equal(compareInputs(current, inventory(edited, undefined, selected)).eligible, false);
});
