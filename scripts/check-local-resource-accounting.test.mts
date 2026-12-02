import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {validateResourceAccounting, executableBoundaryFixturePresent} from './validate-local-resource-accounting.mjs';
import {deepFreeze, loadResourceAccountingSources} from './local-resource-accounting-sources.mjs';
import {boundedSorterAliases, isProductionMoonSource, localResourceApiIssues} from './local-resource-api-guard.mjs';
import {graphRuntimeSource, registeredResourceEnvironmentCase, registeredDirectTraversalHostCase} from './local-resource-environment-fixtures.mjs';
import {localModuleGraphInputs} from './adapter-module-graph.mjs';
import type {AccountingSources} from './local-resource-accounting-sources.mjs';
import type {
  EvidenceFixture, FamilyInventory, ProductionRouteInventory, RelationInventory, ResourceAuditManifest, ResourceRoute,
} from './local-resource-accounting-contracts.mjs';

type ManifestFixture = ResourceAuditManifest & Required<Pick<ResourceAuditManifest,
  'production_routes' | 'profiles' | 'bindings' | 'assured_production_paths' | 'required_facets' | 'required_phases'>> & {
  inventories: {rela: string; families: string};
};
type RouteInventoryFixture = ProductionRouteInventory &
  Required<Pick<ProductionRouteInventory, 'routes' | 'mixed_paths'>>;
type ManifestMutation = (manifest: ManifestFixture) => void;
type RouteMutation = (routes: RouteInventoryFixture) => void;
type FixtureFamilyInventory = FamilyInventory & {
  current_graph_profile: {classification: Record<string, string>};
};

function requireFixtureValue<Value>(value: Value | undefined): Value {
  assert.ok(value !== undefined, 'Missing required fixture value');
  return value;
}

function requireFixtureEntry<Entry>(entries: readonly Entry[] | undefined,
  matches: (entry: Entry, index: number, values: readonly Entry[]) => unknown): Entry {
  return requireFixtureValue(entries?.find(matches));
}

const root = fileURLToPath(new URL('../', import.meta.url));
const script = join(root, 'scripts/check-local-resource-accounting.mjs');
const source = join(
  root,
  'docs/reviews/2026-09-23-local-resource-accounting-audit.json',
);

const manifestTemplate = deepFreeze<ManifestFixture>(JSON.parse(readFileSync(source, 'utf8')));
const routesTemplate = deepFreeze<RouteInventoryFixture>(JSON.parse(readFileSync(join(
  root, manifestTemplate.production_routes,
), 'utf8')));
const gapsTemplate = readFileSync(join(
  root, 'docs/reviews/2026-09-19-sga-veca-tea-local-gaps.md',
), 'utf8');
const sourceTemplate = loadResourceAccountingSources({
  root, manifest: manifestTemplate, routes: routesTemplate,
});

function fixtureSource(file: string) {
  const record = sourceTemplate[file];
  assert.ok(record?.exists && !record.directory, `Missing fixture source: ${file}`);
  return record;
}

function fixtureFamilyInventory(file: string): FixtureFamilyInventory {
  return requireFixtureValue(fixtureSource(file).json) as FixtureFamilyInventory;
}

function exitedWithFailure(error: unknown): error is {status: 1; stderr?: unknown} {
  return typeof error === 'object' && error !== null && 'status' in error && error.status === 1;
}
const currentPartialGraphOperations = ['shortest_path', 'reach', 'graft_graph', 'mean_graphs'];
const missingDirectGraphErrors = ['shortest_path', 'reach'].flatMap(operation => [
  `SGA ${operation}: entrypoint boundary assurance is missing`,
  `SGA ${operation}: entrypoint work/workspace assurance is missing`,
]);

// Refusal counterfixtures are explicit synthetic source snapshots. The current
// inventory has no blocked Graph operations and is never rewritten by a test.
function graphRefusalCounterfixture() {
  const file = join(root, manifestTemplate.inventories.families);
  const coverage = structuredClone(fixtureFamilyInventory(file));
  const routes = structuredClone(routesTemplate);
  const checkFile = join(root, 'src/program_check/check.mbt');
  let checkText = fixtureSource(checkFile).text;
  for (const operation of currentPartialGraphOperations) {
    coverage.current_graph_profile.classification[operation] = 'blocked';
    requireFixtureEntry(coverage.operations, entry => entry.operation === operation).status = 'blocked';
    const route = requireFixtureEntry(routes.routes, entry => entry.operation === operation);
    for (const key of Object.keys(route) as (keyof ResourceRoute)[]) {
      if (key !== 'inventory' && key !== 'family' && key !== 'operation' && key !== 'profile') {
        delete route[key];
      }
    }
    const key = `              | "${operation}"`;
    assert.ok(checkText.includes(key), operation);
    checkText = checkText.replace(key, '');
  }
  const sources: AccountingSources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({exists: true, text: JSON.stringify(coverage), json: deepFreeze(coverage)}),
    [checkFile]: Object.freeze({...fixtureSource(checkFile), text: checkText})});
  return {root, manifest: manifestTemplate, routes, sources, requireBoundaryComplete: true};
}

function evaluate(mutator?: ManifestMutation, routeMutator?: RouteMutation, args: string[] = [], gapsText?: string) {
  const manifest = structuredClone(manifestTemplate);
  const routes = structuredClone(routesTemplate);
  mutator?.(manifest);
  routeMutator?.(routes);
  return validateResourceAccounting({
    root, manifest, routes,
    sources: loadResourceAccountingSources({
      root, manifest, routes, previousSources: sourceTemplate,
    }),
    requireBoundaryComplete: args.includes('--require-boundary-complete'),
    checkSummary: args.includes('--check-summary'),
    writeSummary: args.includes('--write-summary'),
    gapsText: gapsText ?? gapsTemplate,
  });
}

function run(...args: Parameters<typeof evaluate>) {
  const result = evaluate(...args);
  return (result.errors.length ? result.errors.join('\n') : result.output) + '\n';
}

function apiGuardErrors(sources: AccountingSources) {
  return validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources}).errors.filter(error =>
    error.includes('eager bounded_tuple_sort.prepare reference') ||
    error.includes('must require external_workspace_slots~'));
}

function sorterFixture(code: string, descriptor = 'import { "actql/actql/bounded_tuple_sort" @sort }',
  name = 'consumer.mbt') {
  const directory = join(root, 'src/unregistered_sorter_consumer');
  return Object.freeze({...sourceTemplate,
    [join(directory, 'moon.pkg')]: Object.freeze({exists: true, text: descriptor}),
    [join(directory, name)]: Object.freeze({exists: true, text: code}),
  });
}

test('resource evidence resolves metadata titles through their executable case loop', () => {
  const source = fixtureSource(join(root,
    'adapters/host-node/public-property-name-retention.test.mjs')).text;
  for (const kind of ['join', 'nest', 'interval', 'asof']) {
    const item = {suite: 'node:embedded_property_names',
      role: `${kind}_compound_metadata_public`, case: 'compoundCompletionProgram',
      fixture: `public retained ${kind} source metadata preserves results and post-progress custody`};
    assert.equal(registeredResourceEnvironmentCase(item, source), true);
    for (const [before, after] of [
      [`['${kind}','${item.fixture}']`, `['wrong','${item.fixture}']`],
      ['test(title,', 'unregistered(title,'],
      ['=>verifyRetainedNames(t,`${kind}-source-metadata`,', '=>unrelated(t,`${kind}-source-metadata`,'],
      ['id=>compoundCompletionProgram(id,kind,true),rows,contract)',
        'id=>compoundCompletionProgram(id,kind,false),rows,contract)'],
    ]) {
      assert.ok(source.includes(before), before);
      assert.equal(registeredResourceEnvironmentCase(item, source.replace(before, after)), false);
    }
    assert.equal(registeredResourceEnvironmentCase({...item, fixture: 'absent'}, source), false);
  }
});

test('resource sequence evidence keeps both registered overlap cases connected', () => {
  const source = fixtureSource(join(root,
    'adapters/host-node/public-property-name-retention.test.mjs')).text;
  const item = {suite: 'node:embedded_property_names', case: 'sequencePositionProgram',
    fixture: 'public retained sequence ${overlap} position copies preserve results and cleanup custody'};
  assert.equal(registeredResourceEnvironmentCase(item, source), true);
  for (const [before, after] of [
    ["['allow','disallow']", "['allow']"],
    [`test(\`${item.fixture}\`,`, `unregistered(\`${item.fixture}\`,`],
    ['id=>sequencePositionProgram(id,overlap),', 'id=>unrelated(id,overlap),'],
  ]) {
    assert.ok(source.includes(before), before);
    assert.equal(registeredResourceEnvironmentCase(item, source.replace(before, after)), false);
  }
  assert.equal(registeredResourceEnvironmentCase({...item, fixture: 'absent'}, source), false);
});

const registeredGraphCase: typeof registeredResourceEnvironmentCase = (item, source, registry, operation) =>
  registeredResourceEnvironmentCase(item, graphRuntimeSource(source), registry, operation);

test('resource Graph evidence follows the captured registry and the suite registration', () => {
  const source = fixtureSource(join(root, 'scripts/graph-public-host.test.mts')).text;
  const registry = fixtureSource(join(root, 'scripts/fixtures/graph-host-cases.mts')).text;
  const item = {suite: 'node:graph_public_host', role: 'graph_projection_public_store',
    fixture: 'presence selection sort and take survives Relation Store and public Named Results through local'};
  assert.equal(registeredGraphCase(item, source, registry, 'node_rows'), true);
  for (const [before, after] of [
    ["'./fixtures/graph-host-cases.mjs'", "'./unrelated.mjs'"],
    ['of graphPublicHostCases', 'of unrelatedCases'],
    ['test(name,', 'unregistered(name,'],
    ["presenceFilterScenario(empty, profile === 'presence-selection')", 'unrelated(empty)'],
  ]) {
    assert.ok(source.includes(before), before);
    assert.equal(registeredGraphCase(item, source.replace(before, after), registry, 'node_rows'), false);
  }
  for (const [before, after] of [
    ["['local','remote']", "['remote']"],
    ['Object.entries(profiles)', 'Object.entries(unrelated)'],
    ['name:`${title} ${mode}`', 'name:`${title}${mode}`'],
    ["'presence-selection':", "'presence-selection-absent':"],
  ]) {
    assert.ok(registry.includes(before), before);
    assert.equal(registeredGraphCase(item, source, registry.replace(before, after), 'node_rows'), false);
  }
  assert.equal(registeredGraphCase(item, source, '', 'node_rows'), false);
  assert.equal(registeredGraphCase({...item, fixture: 'absent'}, source, registry, 'node_rows'), false);
  assert.equal(registeredGraphCase(item, source, registry, 'edge_rows'), false,
    'the node-only selection case cannot establish edge projection custody');
  const projection = {...item,
    fixture: 'Graph row projections preserve presence through Store and public local'};
  for (const operation of ['node_rows', 'edge_rows']) {
    assert.equal(registeredGraphCase(projection, source, registry, operation), true);
  }
  const missingEdges = source.replace(/(for \(const projection of \['node_rows'),'edge_rows'(\][^)\n]*\) \{\s*const document = structuredClone\(presenceFixture\);)/u,
    '$1$2');
  assert.notEqual(missingEdges, source);
  assert.equal(registeredGraphCase(projection, missingEdges, registry, 'edge_rows'), false);
});

const graphOperationCancellationEvidence = [
  ['reach', 'reach', 'graph-reach', 'Graph Reach preserves typed selectors and depth through Store reload and public'],
  ['shortest_path', 'shortest', 'graph-shortest', 'Graph Shortest preserves selected paths through Store reload and public'],
  ['graft_graph', 'graft', 'graph-graft', 'Graph graft preserves complete records through Store reload and public'],
  ['mean_graphs', 'mean', 'graph-mean', 'Graph Mean preserves explicit samples through Store reload and public'],
];

test('current Graph cancellation evidence resolves the actual positive-work operation cases', () => {
  const source = fixtureSource(join(root, 'scripts/graph-public-host.test.mts')).text;
  const registry = fixtureSource(join(root, 'scripts/fixtures/graph-host-cases.mts')).text;
  for (const [operation, prefix, , title] of graphOperationCancellationEvidence) {
    for (const mode of ['local', 'remote']) {
      const item = {suite: 'node:graph_public_host', case: 'assertOperationCancellation',
        role: `${prefix}_public_in_flight_cancel_cleanup`,
        fixture: `${title} ${mode}${prefix === 'mean' ? ' (asymmetric)' : ''}`};
      assert.equal(registeredGraphCase(item, source, registry, operation), true,
        `${operation}/${mode}`);
    }
  }
});

test('current Graph cancellation evidence refuses missing work stop cleanup and reuse checks', () => {
  const source = fixtureSource(join(root, 'scripts/graph-public-host.test.mts')).text;
  const registry = fixtureSource(join(root, 'scripts/fixtures/graph-host-cases.mts')).text;
  for (const [before, after] of [
    ["name === 'local_compute_advanced' && detail.task === cancellationTask", "name === 'computed' && detail.task === cancellationTask"],
    ['assert.ok(BigInt(detail.work) > 0n)', 'assert.ok(BigInt(detail.work) >= 0n)'],
    ['await releaseCancellation', 'void releaseCancellation'],
    ['await cancelled.cancel()', 'await cancelled.status()'],
    ["assert.notEqual(pending.control", "assert.equal(pending.control"],
    ["assert.equal(stopped.control", "assert.notEqual(stopped.control"],
    ["await assert.rejects(cancelled.result(name).all())", "await cancelled.result(name).all()"],
    ["assert.deepEqual(repeated.ref, cancelled.ref)", "assert.notDeepEqual(repeated.ref, cancelled.ref)"],
    ["assert.equal(physicalSteps.filter(name => name === 'local_compute_advanced').length, advanced)", "assert.ok(advanced >= 0)"],
  ]) {
    assert.ok(source.includes(before), before);
    const item = {suite: 'node:graph_public_host', case: 'assertOperationCancellation',
      role: 'reach_public_in_flight_cancel_cleanup',
      fixture: graphOperationCancellationEvidence[0][3] + ' local'};
    assert.equal(registeredGraphCase(item, source.replace(before, after), registry, 'reach'), false,
      before);
  }
});

test('current Graph cancellation evidence cannot borrow another operation basic Mean or a missing call', () => {
  const source = fixtureSource(join(root, 'scripts/graph-public-host.test.mts')).text;
  const registry = fixtureSource(join(root, 'scripts/fixtures/graph-host-cases.mts')).text;
  for (const [operation, prefix, , title] of graphOperationCancellationEvidence) {
    const item = {suite: 'node:graph_public_host', case: 'assertOperationCancellation',
      role: `${prefix}_public_in_flight_cancel_cleanup`,
      fixture: `${title} local${prefix === 'mean' ? ' (asymmetric)' : ''}`};
    assert.equal(registeredGraphCase(item, source, registry,
      operation === 'reach' ? 'shortest_path' : 'reach'), false);
    assert.equal(registeredGraphCase({...item, fixture: 'absent'}, source, registry, operation), false);
  }
  const mean = {suite: 'node:graph_public_host', case: 'assertOperationCancellation',
    role: 'mean_public_in_flight_cancel_cleanup',
    fixture: graphOperationCancellationEvidence[3][3] + ' local'};
  assert.equal(registeredGraphCase(mean, source, registry, 'mean_graphs'), false);
  for (const [before, operation, prefix, title] of [
    ["await assertOperationCancellation(cancellationSample, 3)", 'reach', 'reach', graphOperationCancellationEvidence[0][3]],
    ["if (graft) await assertOperationCancellation(graphGraftSourceSuccesses[0], 3)", 'graft_graph', 'graft', graphOperationCancellationEvidence[2][3]],
    ["if (profile !== 'graph-mean' || partition === 'asymmetric')", 'mean_graphs', 'mean', graphOperationCancellationEvidence[3][3]],
  ]) {
    assert.ok(source.includes(before), before);
    const item = {suite: 'node:graph_public_host', case: 'assertOperationCancellation',
      role: `${prefix}_public_in_flight_cancel_cleanup`,
      fixture: `${title} local${prefix === 'mean' ? ' (asymmetric)' : ''}`};
    assert.equal(registeredGraphCase(item, source.replace(before, 'removed_operation_cancel'), registry, operation), false);
  }
});

test('resource validation refuses a detached captured Graph fixture registry', () => {
  const file = join(root, 'scripts/fixtures/graph-host-cases.mts');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({exists: true, text: ''})});
  const errors = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources, requireBoundaryComplete: true}).errors;
  for (const operation of ['node_rows', 'edge_rows']) {
    assert.ok(errors.some(error => error.startsWith(`Bridge ${operation}: missing environment fixture`)));
  }
});

// Count actual lexer entries in the unchanged source guard, not elapsed-time thresholds.
// The injected observation has no production API and does not cache validation results.
function observedResourceLexer() {
  const source = readFileSync(join(root, 'scripts/local-resource-api-guard.mjs'), 'utf8');
  const declaration = 'function tokens(source) {';
  assert.equal(source.split(declaration).length, 2);
  const body = source.replace("import path from 'node:path';", '')
    .replace(/^export /gmu, '')
    .replace(declaration, declaration + '\nlexicalCalls++;');
  return new Function('path', 'let lexicalCalls = 0;\n' + body +
    '\nreturn {boundedSorterAliases, localResourceApiIssues, calls: () => lexicalCalls};')(
    {basename, dirname, relative, resolve});
}

test('resource lexer reuses identical frozen source bytes without sharing alias results', () => {
  const api = observedResourceLexer();
  const text = 'import { "actql/actql/bounded_tuple_sort" @sort }';
  const snapshot = Object.freeze({exists: true, text});
  for (let index = 0; index < 8; index++) {
    const aliases = api.boundedSorterAliases(text, snapshot);
    assert.deepEqual([...aliases], ['sort']);
    aliases.clear();
  }
  assert.equal(api.calls(), 1, 'the same immutable source needs one lexical scan');
  assert.deepEqual([...api.boundedSorterAliases('import {}', snapshot)], []);
  assert.equal(api.calls(), 2, 'different bytes never borrow the captured tokens');
  const mutable = {text};
  api.boundedSorterAliases(text, mutable);
  api.boundedSorterAliases(text, mutable);
  assert.equal(api.calls(), 4, 'mutable source is scanned on every invocation');
  const getter = Object.freeze({get text() { throw new Error('SnapshotGetterMustNotRun'); }});
  api.boundedSorterAliases(text, getter);
  api.boundedSorterAliases(text, getter);
  assert.equal(api.calls(), 6, 'a frozen accessor is not an immutable captured text value');
});

test('resource lexer reuse keeps eager-reference checks and errors fresh for every snapshot', () => {
  const api = observedResourceLexer(), directory = '/source-only-resource-lexer';
  const file = resolve(directory, 'src/consumer/main.mbt');
  const sources = Object.freeze({
    [resolve(directory, 'src/managed_record_storage/append_steps.mbt')]: Object.freeze({exists: true,
      text: 'pub fn start_append(external_workspace_slots~ : Int) -> Unit {}'}),
    [resolve(directory, 'src/managed_record_runtime/output.mbt')]: Object.freeze({exists: true,
      text: 'pub fn start_record_append(external_workspace_slots~ : Int) -> Unit {}'}),
    [resolve(directory, 'src/consumer/moon.pkg')]: Object.freeze({exists: true,
      text: 'import { "actql/actql/bounded_tuple_sort" @sort }'}),
    [file]: Object.freeze({exists: true, text: 'fn f() { @sort.prepare(keys, slots) }'}),
  });
  const first = api.localResourceApiIssues({root: directory, sources});
  assert.equal(first.length, 1); assert.match(first[0], /eager bounded_tuple_sort\.prepare reference/u);
  const scanned = api.calls();
  first.push('caller-owned change');
  const second = api.localResourceApiIssues({root: directory, sources});
  assert.equal(second.length, 1); assert.notEqual(first, second);
  assert.equal(api.calls(), scanned, 'validation reruns while immutable lexical work is reused');
  const changed = Object.freeze({...sources,
    [file]: Object.freeze({exists: true, text: 'fn f() { @sort.prepare_deferred(keys, slots) }'})});
  assert.deepEqual(api.localResourceApiIssues({root: directory, sources: changed}), []);
  assert.equal(api.calls(), scanned + 1, 'changed frozen bytes receive a fresh scan');
  assert.equal(api.localResourceApiIssues({root: directory, sources}).length, 1);
});

test('bounded resource API guard accepts current source and rejects eager consumers', () => {
  assert.deepEqual(apiGuardErrors(sourceTemplate), []);
  let checked = 0;
  for (const [file, source] of Object.entries(sourceTemplate)) {
    if (!source.exists || !isProductionMoonSource(file)) continue;
    const descriptor = sourceTemplate[join(dirname(file), 'moon.pkg')]?.text;
    if (!descriptor) continue;
    assert.ok(!source.directory);
    for (const alias of boundedSorterAliases(descriptor)) {
      const marker = `@${alias}.prepare_deferred`;
      if (!source.text.includes(marker)) continue;
      checked++;
      const sources = Object.freeze({...sourceTemplate,
        [file]: Object.freeze({...source, text: source.text.replace(marker, `@${alias}.prepare`)}),
      });
      assert.match(apiGuardErrors(sources).join('\n'), /eager bounded_tuple_sort\.prepare reference/u);
    }
  }
  assert.ok(checked > 0, 'must mutate actual bounded sorter consumers');
});

test('bounded sorter guard resolves import aliases and catches function-value references', () => {
  for (const [descriptor, code] of [
    ['import { "actql/actql/bounded_tuple_sort" @alternate }',
      'fn bad() { @alternate.prepare(keys, slots) }'],
    ['import { "actql/actql/bounded_tuple_sort"\n @alternate }',
      'fn bad() { @alternate \n . /* gap */ prepare \n (keys, slots) }'],
    ['import { "actql/actql/bounded_tuple_sort" @alternate }',
      'fn bad() { let eager = @alternate.prepare; eager(keys, slots) }'],
    ['import { "actql/actql/bounded_tuple_sort" }',
      'fn bad() { let eager = @bounded_tuple_sort.prepare }'],
    ['import { "actql/actql/bounded_tuple_sort" @sort }',
      String.raw`fn bad() { let label = "sort: \{@sort.prepare([["a"]], slots)}" }`],
    ['import { "actql/actql/bounded_tuple_sort" @sort }',
      String.raw`fn bad() {
        let label =
          $|sort: \{ { let eager = @sort.prepare; eager(keys, slots) } }
      }`],
  ]) {
    const errors = apiGuardErrors(sorterFixture(code, descriptor));
    assert.equal(errors.length, 1);
    assert.match(errors[0], /unregistered_sorter_consumer\/consumer\.mbt: eager/u);
  }
});

test('bounded sorter guard ignores comments, literal mentions, and test code', () => {
  const code = String.raw`
    // @sort.prepare(keys, slots)
    /* @sort.prepare /* nested comment */ (keys, slots) */
    fn allowed() {
      let quoted = "@sort.prepare with an escaped \" quote"
      let raw =
        #|@sort.prepare(keys, slots)
      let multiline =
        $|@sort.prepare(keys, slots)
      let character = '"'
      let sorter = @sort.prepare_deferred(keys, slots)
    }
    test "eager compatibility still works" {
      let eager = @sort.prepare
      if true { eager(keys, slots) }
    }
    test { @sort.prepare(keys, slots) }
  `;
  assert.deepEqual(apiGuardErrors(sorterFixture(code)), []);
  for (const name of ['compatibility_test.mbt', 'compatibility_wbtest.mbt', 'compatibility_bbtest.mbt']) {
    assert.deepEqual(apiGuardErrors(sorterFixture('@sort.prepare(keys, slots)', undefined, name)), []);
  }
  assert.equal(apiGuardErrors(sorterFixture(code + '\nfn bad() { @sort.prepare }')).length, 1);
});

test('bounded sorter guard matches the exact production import, not spelling alone', () => {
  for (const descriptor of [
    'import { "another/module/bounded_tuple_sort" @sort }',
    'import { "actql/actql/bounded_tuple_sort_extra" @sort }',
    '// import { "actql/actql/bounded_tuple_sort" @sort }',
    '/* import { "actql/actql/bounded_tuple_sort" @sort } */',
    'note = "actql/actql/bounded_tuple_sort"',
    'import { "actql/actql/bounded_tuple_sort" @sort } for "test"',
    'import { "actql/actql/bounded_tuple_sort" @sort } for "wbtest"',
  ]) {
    assert.deepEqual(apiGuardErrors(sorterFixture('fn allowed() { @sort.prepare }', descriptor)), []);
  }
  assert.deepEqual(apiGuardErrors(sorterFixture('fn allowed() { @sort.prepare }',
    'import { "actql/actql/bounded_tuple_sort" @actual_sort }')), []);
  assert.equal(apiGuardErrors(sorterFixture('fn bad() { @sort.prepare }',
    '/* import { "another/module" @sort } */\nimport { "actql/actql/bounded_tuple_sort" @sort }')).length, 1);
});

test('resource snapshots discover new nested bounded sorter consumers without inventory entries', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-resource-api-'));
  const consumer = join(directory, 'src/new/nested_consumer');
  const file = join(consumer, 'new.mbt');
  try {
    mkdirSync(consumer, {recursive: true});
    writeFileSync(join(directory, 'package.json'), '{}');
    writeFileSync(join(directory, 'inventory.json'), '{}');
    writeFileSync(join(consumer, 'moon.pkg'),
      'import { "actql/actql/bounded_tuple_sort" @fresh }');
    writeFileSync(file, 'fn bad() { let eager = @fresh.prepare }');
    writeFileSync(join(consumer, 'compatibility_wbtest.mbt'), '@fresh.prepare');
    const manifest = {inventories: {rela: 'inventory.json', families: 'inventory.json'}};
    const first = loadResourceAccountingSources({root: directory, manifest, routes: {}});
    assert.equal(first[file].text, 'fn bad() { let eager = @fresh.prepare }');
    assert.ok(Object.isFrozen(first[file]));
    assert.equal(first[join(consumer, 'compatibility_wbtest.mbt')], undefined);
    const eagerErrors = (sources: AccountingSources) => localResourceApiIssues({root: directory, sources})
      .filter(error => error.includes('eager bounded_tuple_sort.prepare reference'));
    assert.equal(eagerErrors(first).length, 1);
    writeFileSync(file, 'fn good() { @fresh.prepare_deferred(keys, slots) }');
    assert.equal(eagerErrors(first).length, 1, 'validation reads captured bytes only');
    const reused = loadResourceAccountingSources({root: directory, manifest,
      routes: {}, previousSources: first});
    assert.equal(eagerErrors(reused).length, 1);
    const fresh = loadResourceAccountingSources({root: directory, manifest, routes: {}});
    assert.deepEqual(eagerErrors(fresh), []);
    assert.equal(eagerErrors(first).length, 1, 'a fresh load must not alter an older snapshot');
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
});

test('record append APIs cannot restore optional caller workspace reservations', () => {
  for (const relative of ['src/managed_record_storage/append_steps.mbt',
    'src/managed_record_runtime/output.mbt']) {
    const file = join(root, relative);
    const marker = 'external_workspace_slots~ : Int';
    assert.ok(fixtureSource(file).text.includes(marker));
    for (const replacement of ['external_workspace_slots? : Int = 0',
      'external_workspace_slots? : Int', 'external_workspace_slots~ : Int = 0',
      'external_workspace_slots : Int']) {
      const sources = Object.freeze({...sourceTemplate,
        [file]: Object.freeze({...fixtureSource(file),
          text: fixtureSource(file).text.replace(marker, replacement)}),
      });
      const errors = apiGuardErrors(sources);
      assert.equal(errors.length, 1);
      assert.ok(errors[0].startsWith(relative + ':'));
      assert.match(errors[0], /must require external_workspace_slots~ : Int without a default/u);
    }
  }
});

test('Pool cannot omit caller reservation lifetime evidence', () => {
  for (const role of ['pool_caller_workspace_exact_one_short',
    'pool_caller_workspace_stop_cleanup', 'pool_relation_caller_workspace_exact_one_short']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, item => item.family === 'VecA' && item.operation === 'pool_vectors');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA pool_vectors: ${role} fixture is missing`, 'u'));
  }
});

test('record projections require value, name, stop and public Store evidence', () => {
  for (const operation of ['events', 'vectors']) {
    for (const role of ['record_projection_value_limits',
      'record_projection_stop_cleanup', 'record_projection_name_limits']) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`Bridge ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === 'events');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'record_projection_public_store');
  }), /Bridge events: record projection public Store fixture is missing/u);
});

test('Graph projections require fragment, presence and public Store evidence', () => {
  for (const operation of ['node_rows', 'edge_rows']) {
    for (const role of ['graph_projection_fragment_limits', 'graph_projection_presence_charge',
      'graph_projection_label_limits', 'graph_projection_selection_limits',
      'graph_projection_order_comparison']) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`Bridge ${operation}: ${role} fixture is missing`, 'u'));
    }
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item => item.role !== 'graph_projection_public_store');
    }), new RegExp(`Bridge ${operation}: Graph projection public Store fixture is missing`, 'u'));
  }
});

test('Graph labels require staged Text, reserved arrays and cleanup connections', () => {
  for (const [relative, marker, replacement, message] of [
    ['src/local_bridge/graph_rows.mbt', 'count > source.label_workspace', 'false', 'stepped Graph labels are missing'],
    ['src/local_bridge/graph_rows.mbt', 'source.label_reserved = count', 'source.label_reserved = 0', 'stepped Graph labels are missing'],
    ['src/local_bridge/graph_rows.mbt', '@value.start_recheck_runtime_text(', 'missing_text(', 'stepped Graph labels are missing'],
    ['src/local_bridge/graph_rows.mbt', '@value.advance_recheck_runtime_value(', 'missing_advance(', 'stepped Graph labels are missing'],
    ['src/local_bridge/graph_rows.mbt', '@value.finish_array_value(', '@value.array_value(', 'Graph labels compute synchronously'],
    ['src/local_bridge/events.mbt', '@value.cancel_array_value(builder)', 'missing_cleanup(builder)', 'Graph label cleanup custody is missing'],
  ]) {
    const file = join(root, relative);
    assert.ok(fixtureSource(file).text.includes(marker));
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file), text:fixtureSource(file).text.replaceAll(marker,replacement)}),
    });
    const result = validateResourceAccounting({root, manifest:manifestTemplate, routes:routesTemplate, sources});
    for (const operation of ['node_rows', 'edge_rows']) {
      assert.ok(result.errors.includes(`Bridge ${operation}: ${message}`));
    }
  }
});

test('Graph selection and ordering require retained comparison fragments', () => {
  for (const [relative, marker, replacement, message] of [
    ['src/local_bridge/graph_rows.mbt', 'source.selection_name_offset = offset', 'source.selection_name_offset = 0', 'stepped Graph selection is missing'],
    ['src/local_bridge/graph_rows.mbt', '@canonical.compare_utf16_fragment(', 'missing_raw_compare(', 'stepped Graph selection is missing'],
    ['src/local_bridge/graph_rows.mbt', '@carrier.compare_property_name_fragment(', '@carrier.property_name_identity(', 'Graph selection computes synchronously'],
    ['src/bounded_tuple_sort/sort.mbt', 'value.comparison_offset = offset', 'value.comparison_offset = 0', 'stepped Graph order comparison is missing'],
    ['src/bounded_tuple_sort/sort.mbt', '@canonical.compare_utf16_fragment(', '@canonical.compare_utf16(', 'Graph order comparison computes synchronously'],
  ]) {
    const file = join(root, relative);
    assert.ok(fixtureSource(file).text.includes(marker));
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file), text:fixtureSource(file).text.replaceAll(marker,replacement)}),
    });
    const result = validateResourceAccounting({root, manifest:manifestTemplate, routes:routesTemplate, sources});
    for (const operation of ['node_rows', 'edge_rows']) {
      assert.ok(result.errors.includes(`Bridge ${operation}: ${message}`));
    }
  }
});

test('Graph projections reject missing cursor connections and atomic output', () => {
  const file = join(root, 'src/local_bridge/events.mbt');
  for (const [marker, replacement, message] of [
    ['@carrier.compare_property_name_fragment(', 'missing_fragment(', 'stepped Graph projection is missing'],
    ['@execution.start_admitted_presence_output_row(', 'missing_presence(', 'stepped Graph projection is missing'],
    ['@execution.advance_admitted_output_row(', 'missing_advance(', 'stepped Graph projection is missing'],
    ['@execution.cleanup_admitted_output_row(', 'missing_cleanup(', 'Graph projection cleanup custody is missing'],
    ['@execution.start_admitted_presence_output_row(', '@execution.append_admitted_output_presence(', 'Graph projection output computes synchronously'],
  ]) {
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file), text:fixtureSource(file).text.replaceAll(marker,replacement)}),
    });
    const result = validateResourceAccounting({root, manifest:manifestTemplate, routes:routesTemplate, sources});
    for (const operation of ['node_rows', 'edge_rows']) {
      assert.ok(result.errors.includes(`Bridge ${operation}: ${message}`));
    }
  }
});

test('record projections reject missing production cursor and cleanup connections', () => {
  const file = join(root, 'src/local_bridge/events.mbt');
  for (const [marker, message] of [
    ['@schema.compare_reference_fragment(', 'stepped record projection is missing'],
    ['@execution.start_admitted_output_row(', 'stepped record projection is missing'],
    ['@execution.advance_admitted_output_row(', 'stepped record projection is missing'],
    ['@execution.cleanup_admitted_output_row(', 'record projection cleanup custody is missing'],
  ]) {
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file),
        text: fixtureSource(file).text.replaceAll(marker, 'missing_cursor_connection(')}),
    });
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources});
    for (const operation of ['events', 'vectors']) {
      assert.ok(result.errors.includes(`Bridge ${operation}: ${message}`));
    }
  }
});

test('record Bridges require in-value limits, stop and public Store evidence', () => {
  for (const operation of ['to_events', 'to_vectors']) {
    for (const role of ['bridge_record_value_limits', 'bridge_record_value_stop_cleanup']) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`Bridge ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, r => r.family === 'Bridge' && r.operation === 'to_events');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'bridge_record_value_public_store');
  }), /Bridge to_events: Bridge value public Store fixture is missing/u);
});

test('record Bridges reject missing shared recheck and append connections', () => {
  const file = join(root, 'src/local_bridge/events.mbt');
  for (const [before, after] of [
    ['@value.advance_recheck_runtime_value(', '@execution.producer_read_checked_cell('],
    ['@records.start_record_append(', '@records.append_record('],
  ]) {
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file),
        text: fixtureSource(file).text.replace(before, after)}),
    });
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources});
    for (const operation of ['to_events', 'to_vectors']) {
      assert.ok(result.errors.includes(`Bridge ${operation}: stepped Bridge custody is missing`));
      assert.ok(result.errors.includes(
        `Bridge ${operation}: Bridge value processing computes synchronously`));
    }
  }
});

test('Events input-name matching requires limits, stop and public Store evidence', () => {
  for (const operation of ['window_events', 'watermark_events', 'dedupe_events', 'session']) {
    for (const role of ['events_input_name_limits', 'events_input_name_stop_cleanup']) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, r => r.family === 'TEA' && r.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`TEA ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, r => r.family === 'TEA' && r.operation === 'session');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'events_input_name_public_store');
  }), /TEA session: Events input-name public Store fixture is missing/u);
});

test('Events input-name matching rejects a missing production cursor connection', () => {
  for (const name of ['watermark', 'window', 'dedupe', 'session']) {
    const file = join(root, `src/local_tea/${name}.mbt`);
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file),
        text: fixtureSource(file).text.replace('event_name_equal(', 'atomic_name_equal(')}),
    });
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources});
    assert.ok(result.errors.some(message =>
      message.includes('stepped input-name custody is missing')));
  }
});

test('Events record emission requires limits, stop and public Store evidence', () => {
  for (const operation of ['window_events', 'watermark_events', 'dedupe_events', 'session']) {
    for (const role of ['events_record_emission_limits', 'events_record_emission_stop_cleanup']) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, r => r.family === 'TEA' && r.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`TEA ${operation}: ${role} fixture is missing`, 'u'));
    }
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, r => r.family === 'TEA' && r.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== 'events_record_emission_public_store');
    }), new RegExp(`TEA ${operation}: Events record public Store fixture is missing`, 'u'));
  }
});

test('Events record emission rejects a borrowed suite and missing Host import', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, r => r.family === 'TEA' && r.operation === 'session');
    requireFixtureEntry(route.boundary_tests, item => item.role === 'events_record_emission_limits')
      .suite = 'moon:local_veca';
  }), /TEA session: boundary evidence must be suite-connected on all targets/u);
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-events-record-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'TEA session: Events record public fixture is not suite-connected'));
});

test('Events record emission rejects a missing common append connection', () => {
  for (const name of ['watermark', 'window', 'dedupe', 'session']) {
    const file = join(root, `src/local_tea/${name}.mbt`);
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file),
        text: fixtureSource(file).text.replace('@records.start_record_append(',
          '@records.append_record(')}),
    });
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources});
    assert.ok(result.errors.some(message =>
      message.includes('stepped emission custody is missing')));
    assert.ok(result.errors.some(message =>
      message.includes('record emission computes synchronously')));
  }
});

test('Set requires nested comparison boundary evidence for both operations', () => {
  for (const operation of ['except', 'intersect']) {
    for (const suffix of ['quantum_order', 'work_workspace', 'stop_cleanup']) {
      const role = `${operation}_nested_compare_${suffix}`;
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
          entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`RelA ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
});

test('Score and Normalize require stepped record limits, scans and public Store evidence', () => {
  for (const prefix of ['normalize', 'score']) {
    const operation = prefix === 'score' ? 'score_vectors' : 'normalize_vectors';
    const suffixes = ['record_limits', 'record_stop', 'role_stop', 'unused_stop',
      ...(prefix === 'score' ? ['key_stop_order'] : [])];
    for (const suffix of suffixes) {
      const role = `${prefix}_${suffix}`;
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
          entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`VecA ${operation}: ${role} stepped fixture is missing`, 'u'));
    }
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== `${prefix}_record_public_store`);
    }), new RegExp(`VecA ${operation}: stepped record public Store fixture is missing`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === operation);
      requireFixtureEntry(route.environment_tests, item => item.role === `${prefix}_record_public_store`)
        .suite = 'node:embedded_pool_keys';
    }), /environment evidence must name an executable suite/u);
  }
});

test('Score and Normalize public record evidence requires its actual suite import', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file), text: fixtureSource(file).text.replace(
      "import './public-vector-record-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  for (const operation of ['score_vectors', 'normalize_vectors']) {
    assert.ok(result.errors.includes(
      `VecA ${operation}: vector record public fixture is not suite-connected`));
  }
});

test('Score and Normalize cannot replace the shared stepped append with an atomic call', () => {
  for (const kernel of ['normalize', 'score']) {
    const file = join(root, `src/local_veca/${kernel}.mbt`);
    const operation = kernel === 'score' ? 'score_vectors' : 'normalize_vectors';
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file), text: fixtureSource(file).text.replace(
        '@records.start_record_append(', '@records.append_record(')}),
    });
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources});
    assert.ok(result.errors.includes(
      `VecA ${operation}: stepped record/name/key production connection is missing`));
  }
});

test('DISTINCT requires nested comparison limits, stop and public Store evidence', () => {
  for (const suffix of ['quantum_order', 'stop_cleanup', 'workspace', 'work', 'public_barrier']) {
    const role = `distinct_nested_compare_${suffix}`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'distinct');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`RelA distinct: selected ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'distinct');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'distinct_nested_compare_public_store');
  }), /RelA distinct: nested DISTINCT public Store fixture is missing/u);
});

test('DISTINCT public evidence cannot lose its actual suite import', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-distinct-value-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'RelA distinct: nested DISTINCT public fixture is not suite-connected'));
});

test('filter requires long expression limits, roots and public Store evidence', () => {
  for (const suffix of ['limits', 'control', 'scan', 'root_stop', 'quantum']) {
    const role = `filter_long_expression_${suffix}`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'filter');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`RelA filter: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'filter_long_expression_public_store');
  }), /RelA filter: expression comparison public Store fixture is missing/u);
});

test('filter public expression evidence requires an actual suite connection', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-expression-comparison-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'RelA filter: expression comparison public fixture is not suite-connected'));
});

test('Pool requires stepped key limits, stop and public Store evidence', () => {
  for (const suffix of ['quantum', 'limits', 'stop_cleanup', 'public_barrier']) {
    const role = `pool_long_keys_${suffix}`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'pool_vectors');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA pool_vectors: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_long_keys_public_store');
  }), /VecA pool_vectors: Pool key public Store fixture is missing/u);
});

test('Pool public key evidence requires an actual suite connection', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-pool-key-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'VecA pool_vectors: Pool key public fixture is not suite-connected'));
});

test('nearest requires stepped key limits, stop and public Store evidence', () => {
  for (const suffix of ['quantum', 'limits', 'stop_cleanup', 'public_barrier']) {
    const role = `nearest_long_keys_${suffix}`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'nearest');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA nearest: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'nearest_long_keys_public_store');
  }), /VecA nearest: nearest key public Store fixture is missing/u);
});

test('nearest public key evidence requires an actual suite connection', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-nearest-key-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'VecA nearest: nearest key public fixture is not suite-connected'));
});

test('nearest requires borrowed-name limits, qualification and public Store evidence', () => {
  for (const role of ['nearest_name_limits_stop_cleanup',
    'nearest_name_public_barrier', 'nearest_name_qualification']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'nearest');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA nearest: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'nearest_name_public_store');
  }), /VecA nearest: nearest name public Store fixture is missing/u);
});

test('nearest cannot replace borrowed-name admission by flattened spelling', () => {
  const file = join(root, 'src/local_veca/nearest.mbt');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace('compare_reference_fragment(', 'reference_name(')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'VecA nearest: nearest borrowed-name production boundary is missing'));
});

test('VecA Relation input requires nested limits, shared scans and public custody evidence', () => {
  for (const [operation, prefix, publicName] of [
    ['nearest', 'nearest', 'nearest'], ['pool_vectors', 'pool', 'Pool'],
  ]) {
    for (const suffix of ['limits_stop_cleanup', 'shared_vector']) {
      const role = `${prefix}_relation_input_${suffix}`;
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
          entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
      }), new RegExp(`VecA ${operation}: ${role} fixture is missing`, 'u'));
    }
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== `${prefix}_relation_input_public_store`);
    }), new RegExp(`VecA ${operation}: ${publicName} Relation input public Store fixture is missing`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === operation);
      requireFixtureEntry(route.boundary_tests, item =>
        item.role === `${prefix}_relation_input_shared_vector`).suite = 'moon:local_veca';
    }), new RegExp(`VecA ${operation}: boundary evidence must be suite-connected on all targets`, 'u'));
  }
});

test('Pool output requires shared append accounting and public stop custody evidence', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    requireFixtureEntry(route.boundary_tests, item =>
      item.role === 'pool_qualified_name_wire_sinks').suite = 'moon:local_veca';
  }), /VecA pool_vectors: boundary evidence must be suite-connected on all targets/u);
  for (const role of ['pool_output_limits_stop_cleanup',
    'pool_output_record_limits', 'pool_output_record_cleanup',
    'pool_output_owner_exclusion', 'pool_identity_hash_limits',
    'pool_identity_collision_cleanup', 'pool_identity_collision_equality',
    'pool_identity_output_control_stop', 'pool_record_contract_names',
    'pool_record_contract_workspace', 'pool_record_contract_cleanup',
    'pool_record_contract_pair_limits', 'pool_record_contract_binding',
    'pool_member_encoding_limits_stop', 'pool_member_encoding_shared_text',
    'pool_member_encoding_shared_cleanup', 'pool_object_name_limits_stop',
    'pool_object_name_shared_limits', 'pool_object_identifier_json_data_separation',
    'pool_json_name_limits_stop', 'pool_json_name_shared_limits',
    'pool_field_binding_limits_stop', 'pool_field_binding_shared_limits',
    'pool_field_binding_collision', 'pool_field_binding_prior_cleanup',
    'pool_field_binding_public_barrier', 'pool_field_binding_bucket_yield',
    'pool_field_binding_typed_role', 'pool_qualified_name_limits',
    'pool_qualified_name_cleanup', 'pool_qualified_name_wire_sinks',
    'pool_qualified_name_wire_unicode', 'pool_name_match_common',
    'pool_name_match_limits', 'pool_name_match_stop',
    'pool_name_match_wide', 'pool_name_match_public_barrier']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'pool_vectors');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA pool_vectors: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    requireFixtureEntry(route.boundary_tests, item =>
      item.role === 'pool_name_match_common').suite = 'moon:local_veca';
  }), /VecA pool_vectors: boundary evidence must be suite-connected on all targets/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_name_match_public_store');
  }), /VecA pool_vectors: Pool name matching public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_output_public_store');
  }), /VecA pool_vectors: Pool output public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_field_binding_public_store');
  }), /VecA pool_vectors: Pool field binding public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_identity_output_public_store');
  }), /VecA pool_vectors: Pool identity output public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_member_encoding_public_store');
  }), /VecA pool_vectors: Pool member encoding public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_object_name_public_store');
  }), /VecA pool_vectors: Pool Object name public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_json_name_public_store');
  }), /VecA pool_vectors: Pool JSON name public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    requireFixtureEntry(route.boundary_tests, item => item.role === 'pool_output_record_limits').suite = 'moon:local_veca';
  }), /VecA pool_vectors: boundary evidence must be suite-connected on all targets/u);
});

test('nearest output requires its shared cursor and operator boundary evidence', () => {
  for (const role of ['nearest_output_row_stop_cleanup',
    'nearest_output_public_barrier', 'nearest_output_composite_order',
    'nearest_output_shared_limits', 'nearest_output_shared_cleanup']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'nearest');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA nearest: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'nearest_output_public_store');
  }), /VecA nearest: nearest output public Store fixture is missing/u);
});

test('ranking requires stepped comparison limits, roots and public Store evidence', () => {
  for (const suffix of ['quantum', 'limits', 'stop_cleanup', 'components']) {
    const role = `ranking_long_keys_${suffix}`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'merge_rankings');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA merge_rankings: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'ranking_long_keys_public_store');
  }), /VecA merge_rankings: ranking key public Store fixture is missing/u);
});

test('ranking output requires its logical limits and shared cursor custody evidence', () => {
  for (const role of ['ranking_output_logical_limits',
    'ranking_output_row_stop_cleanup', 'ranking_output_shared_limits',
    'ranking_output_shared_cleanup']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'merge_rankings');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA merge_rankings: ${role} fixture is missing`, 'u'));
  }
});

test('ranking input requires unused-value limits, shared scans and public custody evidence', () => {
  for (const role of ['ranking_input_value_limits_stop_cleanup',
    'ranking_input_shared_vector', 'ranking_input_shared_json_text']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'merge_rankings');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA merge_rankings: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'ranking_input_public_store');
  }), /VecA merge_rankings: ranking input public Store fixture is missing/u);
  for (const role of ['ranking_input_shared_vector',
    'ranking_input_shared_json_text']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'merge_rankings');
      requireFixtureEntry(route.boundary_tests, item => item.role === role).suite = 'moon:local_veca';
    }), /VecA merge_rankings: boundary evidence must be suite-connected on all targets/u);
  }
});

test('ranking name matching requires shared scans, exact limits and public custody', () => {
  for (const role of ['ranking_name_match_common', 'ranking_name_match_limits_stop',
    'ranking_name_match_wide_overlap', 'ranking_name_match_public_barrier']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.operation === 'merge_rankings');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`VecA merge_rankings: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.operation === 'merge_rankings');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'ranking_name_match_public_store');
  }), /VecA merge_rankings: ranking name matching public Store fixture is missing/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.operation === 'merge_rankings');
    requireFixtureEntry(route.boundary_tests, item => item.role === 'ranking_name_match_common')
      .suite = 'moon:local_veca';
  }), /VecA merge_rankings: boundary evidence must be suite-connected on all targets/u);
});

test('ranking public evidence requires an actual suite connection', () => {
  const file = join(root, 'adapters/host-node/embedded-installation.test.mjs');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file),
      text: fixtureSource(file).text.replace(
        "import './public-ranking-key-retention.test.mjs';", '')}),
  });
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes(
    'VecA merge_rankings: ranking key public fixture is not suite-connected'));
});

test('interval join requires stepped Text comparison boundary evidence', () => {
  for (const role of [
    'interval_long_text_compare_quantum_order',
    'interval_long_text_compare_stop_cleanup',
    'interval_long_text_compare_work_workspace',
    'interval_long_text_whole_work_workspace',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'interval_join');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA interval_join: ${role} fixture is missing`, 'u'));
  }
});

function runCli(mutator?: ManifestMutation, routeMutator?: RouteMutation,
  args: string[] = [], gapsText?: string | symbol, observeDirectory?: (directory: string) => void) {
  const manifest: ManifestFixture = JSON.parse(readFileSync(source, 'utf8'));
  mutator?.(manifest);
  const directory = mkdtempSync(join(tmpdir(), 'actql-resource-audit-'));
  try {
    observeDirectory?.(directory);
    let gapsTarget;
    if (gapsText !== undefined) {
      gapsTarget = join(directory, 'gaps.md');
      // The fixture also submits a non-text value to test failed setup cleanup.
      writeFileSync(gapsTarget, gapsText as string);
    }
    if (routeMutator) {
      const routes: RouteInventoryFixture = JSON.parse(readFileSync(join(
        root, manifest.production_routes,
      ), 'utf8'));
      routeMutator(routes);
      const routesTarget = join(directory, 'routes.json');
      writeFileSync(routesTarget, JSON.stringify(routes));
      manifest.production_routes = routesTarget;
    }
    const target = join(directory, 'manifest.json');
    writeFileSync(target, JSON.stringify(manifest));
    try {
      return execFileSync(process.execPath, [script, ...args], {
        cwd: root,
        env: {
          ...process.env,
          ACTQL_LOCAL_RESOURCE_AUDIT: target,
          ...(gapsTarget ? {ACTQL_LOCAL_RESOURCE_GAPS: gapsTarget} : {}),
        },
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'pipe'],
      });
    } catch (error) {
      return String((error as {stderr?: string | Buffer}).stderr);
    }
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
}

test('resource audit fixtures are reclaimed on success, rejection, and setup failure', () => {
  const directories: string[] = [];
  const observe = (directory: string) => directories.push(directory);
  assert.match(runCli(undefined, undefined, [], undefined, observe),
    /68 operations, 5 implementation profiles/u);
  assert.match(runCli(manifest => { manifest.bindings = []; },
    undefined, [], undefined, observe), /bindings must exactly preserve/u);
  assert.throws(() => runCli(undefined,
    () => { throw new Error('route fixture failure'); },
    [], 'partial fixture', observe), /route fixture failure/u);
  assert.throws(() => runCli(undefined, undefined, [], Symbol('invalid'), observe),
    {code: 'ERR_INVALID_ARG_TYPE'});
  assert.equal(directories.length, 4);
  for (const directory of directories) assert.equal(existsSync(directory), false);
});

test('resource gate distinguishes complete bounded resource evidence from partial public acceptance', () => {
  const result = evaluate(undefined, undefined, ['--check-summary']);
  assert.deepEqual(result.errors, []);
  assert.match(result.output, /68 operations, 5 implementation profiles, 68 production routes mapped, 0 typed pre-execution refusals \(not execution success\), 68 with operation-specific boundary records, 68 with four-role boundary evidence, 68 with full work\/workspace assurance, 122 with path-scoped work\/workspace evidence, 0 with selected-only assurance; full boundary completion is not asserted/);
  const coverage = fixtureFamilyInventory(join(root, manifestTemplate.inventories.families));
  for (const operation of currentPartialGraphOperations) {
    const entry = requireFixtureEntry(coverage.operations, entry => entry.operation === operation);
    assert.equal(entry.status, 'partial');
    assert.ok(requireFixtureValue(entry.completed_layers).includes('resources'));
    const route = requireFixtureEntry(routesTemplate.routes, entry => entry.operation === operation);
    if (['reach', 'shortest_path'].includes(operation)) {
      assert.ok(requireFixtureValue(entry.completed_layers).includes('cancellation'));
      assert.ok(requireFixtureValue(route.path_assurance).entrypoint);
      assert.ok(requireFixtureValue(route.resource_assurance).entrypoint);
      assert.ok(requireFixtureValue(route.path_assurance).selected_entrypoint);
      assert.ok(requireFixtureValue(route.resource_assurance).selected_entrypoint);
    } else {
      assert.ok(requireFixtureValue(entry.completed_layers).includes('cancellation'));
      assert.ok(requireFixtureValue(route.path_assurance).entrypoint);
      assert.ok(requireFixtureValue(route.resource_assurance).entrypoint);
    }
  }
});

for (const operation of currentPartialGraphOperations) {
  test(`current Graph ${operation} reports missing shape, key and source without crashing`, () => {
    for (const field of ['dispatch', 'entrypoint'] as const) {
      for (const replacement of [undefined, null, {}, {path: 'src/absent-current-graph.mbt'}]) {
        const result = evaluate(undefined, routes => {
          Object.assign(requireFixtureEntry(routes.routes, route => route.operation === operation),
            {[field]: replacement});
        });
        assert.ok(result.errors.some(error => error.startsWith(`SGA ${operation}:`) &&
          (error.includes(`${field} must bind a production source`) ||
            error.includes(`missing ${field} production source`))), `${operation}/${field}`);
        assert.equal(result.errors.includes(`SGA ${operation}: resource layers are incomplete`),
          false);
      }
    }
    assert.match(run(undefined, routes => {
      requireFixtureValue(requireFixtureEntry(routes.routes, route => route.operation === operation).dispatch).marker = '@sga.start_components(';
    }), new RegExp(`SGA ${operation}: current operation must reach its shared bounded Owner`, 'u'));
  });
}

test('current Graph route fixtures cannot borrow another operation or omit a role', () => {
  for (const operation of currentPartialGraphOperations) {
    const route = requireFixtureEntry(routesTemplate.routes, route => route.operation === operation);
    const role = requireFixtureValue(route.boundary_tests)[0].role;
    for (const detach of [
      (item: EvidenceFixture) => { item.role = 'unrelated_role'; },
      (item: EvidenceFixture) => { item.fixture = requireFixtureValue(requireFixtureEntry(routesTemplate.routes, other =>
        other.operation === (operation === 'reach' ? 'shortest_path' : 'reach')).boundary_tests)[0].fixture; },
    ]) {
      assert.match(run(undefined, routes => {
        detach(requireFixtureValue(requireFixtureEntry(routes.routes, value => value.operation === operation).boundary_tests)[0]);
      }), new RegExp(`SGA ${operation}: current ${role} fixture is missing or detached`, 'u'));
    }
  }
});

test('current Graph strict accounting rejects missing direct Host boundaries', () => {
  const result = evaluate(manifest => {
    manifest.assured_production_paths = manifest.assured_production_paths.filter(claim =>
      !(['reach', 'shortest_path'].includes(claim.operation) && claim.path === 'entrypoint'));
  }, routes => {
    for (const operation of ['reach', 'shortest_path']) {
      const route = requireFixtureEntry(routes.routes, entry => entry.operation === operation);
      delete requireFixtureValue(route.path_assurance).entrypoint;
      delete requireFixtureValue(route.resource_assurance).entrypoint;
    }
  }, ['--require-boundary-complete']);
  assert.deepEqual(result.errors, missingDirectGraphErrors);
  for (const operation of ['reach', 'shortest_path']) {
    const route = requireFixtureEntry(routesTemplate.routes, entry => entry.operation === operation);
    const direct = requireFixtureValue(requireFixtureValue(route.boundary_tests).at(-1));
    assert.match(requireFixtureValue(direct.fixture), /direct entrypoint retains exact work workspace and private cancellation$/u);
    assert.notEqual(direct.role, requireFixtureValue(route.path_assurance).selected_entrypoint.exact_limit);
  }
});

test('current Graph registered lifecycle cannot lose its actual public operation barrier', () => {
  const file = join(root, 'scripts/graph-public-host.test.mts');
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file), text: fixtureSource(file).text.replace(
      'await cancelled.cancel()', 'await cancelled.status()')})});
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  for (const operation of currentPartialGraphOperations) {
    assert.ok(result.errors.some(error => error.startsWith(`SGA ${operation}: missing environment fixture`)));
  }
});

test('current Graph traversal aliases retain typed dispatch and both shared budget inputs', () => {
  const file = join(root, 'src/local_sga_provider/graph_pipeline.mbt');
  const source = fixtureSource(file);
  for (const marker of [
    'Some(@lower.GraphTraverseStep(traverse))',
    'max_work: value.limits.max_work,',
    'value.limits.max_workspace_slots,',
  ]) {
    assert.ok(source.text.includes(marker), marker);
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...source, text: source.text.replaceAll(marker, 'removed_current_traversal_input')})});
    const errors = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources}).errors;
    for (const operation of ['reach', 'shortest_path']) assert.ok(errors.includes(
      `SGA ${operation}: current traversal provider loses its shared work/workspace inputs`), marker);
  }
});

test('current Graph resource scope still rejects an inventory classification mismatch', () => {
  const file = join(root, manifestTemplate.inventories.families);
  const coverage = structuredClone(fixtureFamilyInventory(file));
  requireFixtureEntry(coverage.operations, entry => entry.operation === 'reach').status = 'complete';
  const sources = Object.freeze({...sourceTemplate,
    [file]: Object.freeze({...fixtureSource(file), json: deepFreeze(coverage)})});
  const result = validateResourceAccounting({root, manifest: manifestTemplate,
    routes: routesTemplate, sources});
  assert.ok(result.errors.includes('current Graph resource scope must match the authoritative family classification'));
});

test('subtraction resource route requires its independent work boundary and actual shared dispatcher', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, value => value.family === 'SGA' && value.operation === 'subtract_graphs');
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(value => value.role !== 'subtract_empty_work_exact_one_short_and_cleanup');
  }), /SGA subtract_graphs: structural Graph cumulative-work evidence is missing/);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, value => value.family === 'SGA' && value.operation === 'subtract_graphs');
    requireFixtureValue(route.dispatch).marker = '@sga.uninstalled_subtraction(';
  }), /SGA subtract_graphs: dispatch marker does not reach production source/);
});

test('union resource route retains independent work and actual Host cleanup custody evidence', () => {
  const roleNames = ['union_empty_work_exact_one_short_active_cancel_cleanup',
    'union_positive_work_cancel_cleanup', 'union_host_cleanup_failure_retry_custody'];
  for (const removed of roleNames) {
    const result = run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, value => value.family === 'SGA' && value.operation === 'union_graphs');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(value => value.role !== removed);
    });
    assert.match(result, removed === roleNames[0]
      ? /SGA union_graphs: structural Graph cumulative-work evidence is missing/
      : /SGA union_graphs: union positive-work cancellation and cleanup evidence is missing/);
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, value => value.family === 'SGA' && value.operation === 'union_graphs');
    requireFixtureValue(route.dispatch).marker = '@sga.uninstalled_union(';
  }), /SGA union_graphs: dispatch marker does not reach production source/);
});

test('synthetic blocked Graph routes require public refusal and cannot claim execution', () => {
  const fixture = graphRefusalCounterfixture();
  assert.equal(validateResourceAccounting(fixture).errors.some(error =>
    error.includes('current Graph refusals lack') || error.includes('refused consumer')), false);
  for (const operation of currentPartialGraphOperations) {
    for (const field of ['entrypoint', 'resource_assurance', 'path_assurance'] as const) {
      const routes = structuredClone(fixture.routes);
      requireFixtureEntry(routes.routes, route => route.operation === operation)[field] = {};
      assert.match(validateResourceAccounting({...fixture, routes}).errors.join('\n'),
      /refused consumer must not claim an executable or resource-assured route/u);
    }
  }
  for (const field of ['suite', 'path', 'fixture', 'targets'] as const) {
    const routes = structuredClone(fixture.routes);
    delete requireFixtureValue(routes.refusal_boundary)[field];
    assert.match(validateResourceAccounting({...fixture, routes}).errors.join('\n'),
    /current Graph refusals lack the shared required public pre-execution boundary/u);
  }
});

test('synthetic Graph refusal evidence requires durable nonadmission and its problem code', () => {
  const fixture = graphRefusalCounterfixture();
  assert.equal(validateResourceAccounting(fixture).errors.includes(
    'current Graph refusals lack the shared required public pre-execution boundary'), false);
  const file = join(root, 'scripts/graph-public-host.test.mts');
  const source = fixture.sources[file];
  assert.ok(source?.exists && !source.directory);
  for (const [marker, replacement] of [
    ["assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramImplementationLimit')",
      "assertRejectedSubmission(client, canonicalText(rejected), submissionRef, 'ClientProgramInvalidInput')"],
    ['assert.ok(error instanceof ClientError)', 'assert.ok(error)'],
    ["assert.equal(error.code, 'SubmissionNotAccepted')", "assert.equal(error.code, 'SubmissionUnknown')"],
    ['outcome = getSubmissionOutcome(error)', 'outcome = undefined'],
    [".kind, 'not_accepted')", ".kind, 'accepted')"],
    ['.submissionRef, submissionRef)', '.submissionRef, undefined)'],
    ['.problem.code, code)', '.problem.code, undefined)'],
    ["'admission'), false)", "'admission'), true)"],
    ['assert.deepEqual(await client.lookupSubmission(submissionRef), outcome)', 'assert.ok(outcome)'],
    ['const externalInput of [false,true]', 'const externalInput of [false]'],
  ]) {
    assert.ok(source.text.includes(marker), marker);
    const sources = Object.freeze({...fixture.sources,
      [file]: Object.freeze({...source, text: source.text.replace(marker, replacement)})});
    const errors = validateResourceAccounting({...fixture, sources}).errors;
    assert.ok(errors.includes('current Graph refusals lack the shared required public pre-execution boundary'), marker);
  }
});

test('current Graph diagnostics require their own bounded and Host stop fixtures', () => {
  for (const [operation, boundaryRole, hostRole] of [
    ['graph_bounds', 'graph_bounds_work_exact_one_short',
      'graph_bounds_selected_host_in_flight_cancel'],
    ['degree', 'degree_control_work_exact_one_short',
      'degree_selected_host_in_flight_cancel'],
  ]) {
    for (const [field, role] of [
      ['boundary_tests', boundaryRole],
      ['environment_tests', hostRole],
    ] as const) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
          entry.operation === operation);
        route[field] = requireFixtureValue(route[field]).filter(item => item.role !== role);
      }, ['--require-boundary-complete']),
      new RegExp(`SGA ${operation}:`));
    }
  }
});

test('current Graph equality requires its selected value, resource, and Host evidence', () => {
  for (const role of [
    'graph_equality_work_exact_one_short',
    'graph_equality_workspace_exact_one_short',
    'graph_equality_cancel_cleanup',
    'graph_equality_nested_value_work_ceiling',
    'graph_equality_long_text_quantum_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === 'graphs_equal');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }, ['--require-boundary-complete']),
    /SGA graphs_equal: Graph equality control-work evidence is missing/u);
  }
  for (const role of [
    'graph_equality_retained_named_results',
    'graph_equality_host_in_flight_cancel',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === 'graphs_equal');
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }, ['--require-boundary-complete']),
    /SGA graphs_equal: Graph equality control-work evidence is missing/u);
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'graphs_equal');
    requireFixtureValue(route.selected_entrypoint).symbol = 'start_graphs_equal_view';
  }, ['--require-boundary-complete']),
  /SGA graphs_equal: selected Graph operation does not reach its view kernel/u);
});

test('current Delta Host stop records name executable conversion and application fixtures', () => {
  for (const role of ['timer_delivered_input_conversion_cancel_and_cleanup',
    'timer_delivered_bounded_application_cancel_and_cleanup']) {
    const delta = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route=>route.operation==='apply_graph_delta');
    assert.match(run(undefined, routes => {
      requireFixtureEntry(delta(routes).environment_tests, item=>item.role===role).fixture = 'missing-Delta-stop-fixture';
    }), /SGA apply_graph_delta: missing environment fixture missing-Delta-stop-fixture/u);
    assert.match(run(undefined, routes => {
      requireFixtureEntry(delta(routes).environment_tests, item=>item.role===role).targets = ['js','wasm','native'];
    }), /SGA apply_graph_delta: environment evidence must name an executable suite/u);
  }
});

test('Graph constructor cannot borrow foreign boundary or cancellation evidence', () => {
  for (const field of ['path_assurance','resource_assurance'] as const) {
    assert.match(run(undefined, value => {
      delete requireFixtureValue(requireFixtureEntry(value.routes, route=>route.operation==='graph')[field]).entrypoint;
    }), /Bridge graph: keyed production work\/workspace and Host cancellation evidence are required/u);
  }
  for (const role of ['graph_control_work_workspace_exact_one_short',
    'graph_private_capacity_cancel_cleanup']) {
    assert.match(run(undefined, value => {
      const route = requireFixtureEntry(value.routes, route=>route.operation==='graph');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item=>item.role!==role);
    }), /Bridge graph: keyed production work\/workspace and Host cancellation evidence are required/u);
  }
  assert.match(run(undefined, value => {
    requireFixtureEntry(value.routes, route=>route.operation==='graph').environment_tests=[];
  }), /Bridge graph: keyed production work\/workspace and Host cancellation evidence are required/u);
  assert.match(run(undefined, value => {
    const route = requireFixtureEntry(value.routes, route=>route.operation==='graph');
    assert.equal(requireFixtureValue(route.dispatch).marker, '@bridge.start_rows_to_graph(');
    requireFixtureValue(route.dispatch).marker='@bridge.start_rows_to_vectors(';
  }), /Bridge graph: keyed production work\/workspace and Host cancellation evidence are required/u);
});

test('retained source-free Values requires exact admission and Host evidence', () => {
  const values = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route =>
    route.family === 'RelA' && route.operation === 'values');
  for (const role of ['retained_source_free_chain_admission',
    'retained_source_free_chain_rejection',
    'retained_source_free_product_configuration',
    'retained_source_free_product_branch_admission',
    'retained_source_free_branch_execution_and_cancellation', 'retained_source_free_chain_budgets']) {
    assert.match(run(undefined, routes => {
      const route = values(routes);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(test => test.role !== role);
    }), /bounded zero-input Values route lacks its production evidence/u);
  }
  for (const role of ['retained_source_free_chain_rejection',
    'retained_source_free_product_branch_admission',
    'retained_source_free_branch_execution_and_cancellation']) {
    assert.match(run(undefined, routes => {
      requireFixtureEntry(values(routes).boundary_tests, test => test.role === role).case_id =
        'retained_source_free_product_configuration';
    }), /must bind its distinct checked Values boundary/u);
  }
  for (const role of ['retained_source_free_named_results',
    'retained_source_free_empty_input', 'retained_source_free_empty_output',
    'retained_source_free_filter_timer_cleanup', 'retained_source_free_filter_arithmetic',
    'retained_source_free_append_cleanup', 'retained_source_free_finalize_cleanup_retry',
    'retained_source_free_host_exact_budgets', 'retained_source_free_host_work_short',
    'retained_source_free_host_workspace_short']) {
    assert.match(run(undefined, routes => {
      const route = values(routes);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(test => test.role !== role);
    }), new RegExp(`${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    requireFixtureEntry(values(routes).environment_tests, test =>
      test.role === 'retained_source_free_named_results').fixture = 'absent-values-fixture';
  }), /missing environment fixture absent-values-fixture/u);
});

test('Values boundary IDs survive display edits but reject missing, orphaned and duplicate executable cases', () => {
  const file = join(root, 'src/query_integration/local_retained_values_chain_wbtest.mbt');
  const original = fixtureSource(file);
  const marker = '  // resource-case-id: retained_source_free_product_configuration\n';
  const title = 'test "product source-free retained factory executes its exact bounded chain" {';
  const item = requireFixtureValue(requireFixtureEntry(routesTemplate.routes, route => route.family === 'RelA' && route.operation === 'values')
    .boundary_tests).find(item => item.role === 'retained_source_free_product_configuration');
  const inspect = (text: string) => executableBoundaryFixturePresent(requireFixtureValue(item), text);
  assert.ok(original.text.includes(marker) && original.text.includes(title));
  assert.equal(inspect(original.text.replace(title, 'test "renamed bounded chain presentation" {')), true);
  for (const text of [
    original.text.replace(marker, ''),
    marker + original.text.replace(marker, ''),
    original.text.replace(title, 'fn disabled_boundary() {'),
    original.text + '\n' + title + '\n' + marker + '  assert_true(true)\n}\n',
  ]) assert.equal(inspect(text), false);
  assert.equal(executableBoundaryFixturePresent({...item,
    case_id: 'retained_source_free_chain_rejection'}, original.text), false);
});

test('installed retained families require actual product Host fault evidence', () => {
  for (const [family, operation, roles] of [
    ['TEA', 'watermark_events', [
      'installed_retained_events_named_results',
      'installed_retained_events_kernel_cancel',
      'installed_retained_events_filter_arithmetic',
      'installed_retained_events_publication_finalize_cleanup',
    ]],
    ['VecA', 'normalize_vectors', [
      'installed_retained_vectors_named_results',
      'installed_retained_vectors_filter_cancel',
      'installed_retained_vectors_publication_append_cleanup',
    ]],
  ]) {
    const find = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route =>
      route.family === family && route.operation === operation);
    for (const role of roles) {
      assert.match(run(undefined, routes => {
        const route = find(routes);
        route.environment_tests = requireFixtureValue(route.environment_tests).filter(item => item.role !== role);
      }), new RegExp(`${role} fixture is missing`, 'u'));
    }
    assert.match(run(undefined, routes => {
      requireFixtureEntry(find(routes).environment_tests, item => item.role === roles[0])
        .fixture = 'absent-installed-family-case';
    }), /missing environment fixture absent-installed-family-case/u);
  }
});

test('captured retained Host requires acquisition binding and executable fault evidence', () => {
  const filter = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route =>
    route.family === 'RelA' && route.operation === 'filter');
  assert.match(run(undefined, routes => {
    const route = filter(routes);
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'retained_captured_factory_binding');
  }), /reviewed retained_captured_factory_binding fixture is missing/u);
  for (const role of ['retained_file_identity_exact_content',
    'retained_file_capture_identity_lifetime']) {
    assert.match(run(undefined, routes => {
      const route = filter(routes);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`reviewed ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'retained_captured_named_results', 'retained_captured_empty_input',
    'retained_captured_empty_output', 'retained_captured_host_exact_budgets',
    'retained_captured_host_work_short', 'retained_captured_host_workspace_short',
    'retained_captured_progress_timer_cleanup', 'retained_captured_filter_arithmetic',
    'retained_captured_append_cleanup', 'retained_captured_finalize_cleanup_retry',
    'retained_file_identity_delivered_stop', 'retained_file_compute_delivered_stop',
  ]) {
    assert.match(run(undefined, routes => {
      const route = filter(routes);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item => item.role !== role);
    }), new RegExp(`${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    requireFixtureEntry(filter(routes).environment_tests, item =>
      item.role === 'retained_captured_named_results').fixture = 'missing-captured-case';
  }), /missing environment fixture missing-captured-case/u);
});

test('Events as-of view requires its own limits, delivered stop and cleanup proof', () => {
  const asof = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, entry =>
    entry.family === 'TEA' && entry.operation === 'asof_join');
  assert.match(run(undefined, routes => {
    const route = asof(routes);
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'asof_events_exact_one_short_cancel_cleanup');
  }), /TEA asof_join: view_entrypoint exact_limit lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = asof(routes);
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'asof_events_host_cancel_cleanup');
  }), /TEA asof_join: view_entrypoint in_flight_cancel lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    requireFixtureValue(asof(routes).path_assurance).view_entrypoint.cleanup = 'missing_cleanup';
  }), /TEA asof_join: view_entrypoint cleanup lacks an executable fixture/u);
});

test('Relation session chain requires its retained offer, limits and fault evidence', () => {
  const session = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, entry =>
    entry.family === 'TEA' && entry.operation === 'session');
  for (const role of [
    'session_relation_retained_offer', 'session_relation_bounded_chain',
    'session_relation_child_cancel_cleanup', 'session_relation_cumulative_work',
    'session_relation_output_envelope', 'session_empty_finish_limits',
  ]) {
    assert.match(run(undefined, routes => {
      session(routes).boundary_tests = requireFixtureValue(session(routes).boundary_tests)
        .filter(item => item.role !== role);
    }), new RegExp(`TEA session: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'session_relation_retained_publication', 'session_relation_retained_empty',
    'session_relation_retained_chain_stop', 'session_relation_retained_arithmetic',
    'session_relation_retained_append_failure',
    'session_relation_retained_finalize_failure',
    'session_relation_retained_cleanup_retry',
  ]) {
    assert.match(run(undefined, routes => {
      session(routes).environment_tests = requireFixtureValue(session(routes).environment_tests)
        .filter(item => item.role !== role);
    }), new RegExp(`TEA session: ${role} fixture is missing`, 'u'));
  }
});

test('standalone Relation pooling requires registered limits and retained stop evidence', () => {
  const pool = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, entry =>
    entry.family === 'VecA' && entry.operation === 'pool_vectors');
  assert.match(run(undefined, routes => {
    const route = pool(routes);
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'pool_relation_registered_generation');
  }), /VecA pool_vectors: relation_entrypoint operation work lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = pool(routes);
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'pool_relation_registered_limits_stop_cleanup');
  }), /VecA pool_vectors: relation_entrypoint cleanup lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = pool(routes);
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'pool_relation_host_in_flight_cancel');
  }), /VecA pool_vectors: relation_entrypoint in_flight_cancel lacks an executable fixture/u);
});



test('same-stage equality join requires its bounded route and evidence', () => {
  const joinRoute = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, entry =>
    entry.family === 'RelA' && entry.operation === 'join');
  assert.match(run(undefined, routes => {
    delete joinRoute(routes).selected_entrypoint;
  }), /RelA join: bounded selected join provider is missing/u);
  for (const role of [
    'bounded_join_empty_work_workspace_exact_one_short',
    'bounded_join_output_workspace_exact_one_short',
    'bounded_join_split_dag_edges',
    'bounded_join_split_two_consumers',
    'bounded_join_split_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = joinRoute(routes);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA join: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'bounded_join_split_host_timer',
    'bounded_join_split_named_result',
  ]) {
    assert.match(run(undefined, routes => {
      const route = joinRoute(routes);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA join: ${role} fixture is missing`, 'u'));
  }
});


test('global count assurance requires its bounded product path and proofs', () => {
  for (const role of [
    'count_if_work_workspace_exact_one_short',
    'count_if_cancel_cleanup',
    'count_if_two_consumers',
    'count_if_same_stage_two_consumers',
    'count_if_same_stage_cancel_cleanup',
    'direct_group_work_exact_one_short',
    'direct_group_stop_nonpublication',
    'direct_group_two_consumers',
    'direct_group_cancel_cleanup',
    'keyed_count_long_output_exact_one_short',
    'keyed_count_long_output_cancel_cleanup',
    'keyed_count_long_output_two_consumers',
    'keyed_count_long_output_host_cancel_cleanup',
    'keyed_count_raw_rowtable_recheck',
    'keyed_count_same_stage_work_exact_one_short',
    'keyed_count_same_stage_overlap_capacity',
    'count_nested_input_cancel_cleanup',
    'count_nested_value_exact_one_short',
    'count_long_text_input_exact_one_short',
    'count_long_text_input_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'group');
      group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA group: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
      item.role !== 'count_nested_input_host_cancel_cleanup');
  }), /RelA group: count_nested_input_host_cancel_cleanup fixture is missing/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
      item.role !== 'count_nested_input_host_two_consumers');
  }), /RelA group: count_nested_input_host_two_consumers fixture is missing/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
      item.role !== 'keyed_count_same_stage_workspace_exact_one_short');
  }), /RelA group: keyed_count_same_stage_workspace_exact_one_short fixture is missing/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    delete group.global_count_entrypoint;
  }), /RelA group: assurance names an unregistered production path/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
      item.role !== 'global_count_work_workspace_exact_one_short');
  }), /RelA group: global_count_entrypoint exact_limit lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.environment_tests = requireFixtureValue(group.environment_tests).filter(item =>
      item.role !== 'global_count_host_timer');
  }), /RelA group: global_count_entrypoint in_flight_cancel lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.environment_tests = requireFixtureValue(group.environment_tests).filter(item =>
      item.role !== 'count_if_same_stage_timer');
  }), /RelA group: count_if_same_stage_timer fixture is missing/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item =>
      item.role !== 'global_count_two_consumers');
  }), /RelA group: global_count_two_consumers fixture is missing/u);
  assert.match(run(undefined, routes => {
    const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'group');
    group.environment_tests = requireFixtureValue(group.environment_tests).filter(item =>
      item.role !== 'global_count_host_two_consumers');
  }), /RelA group: global_count_host_two_consumers fixture is missing/u);
  for (const role of [
    'global_count_same_stage_two_consumers',
    'global_count_same_stage_timer',
    'keyed_count_values_split_two_consumers',
    'keyed_count_values_split_timer',
    'keyed_count_values_split_publication',
  ]) {
    assert.match(run(undefined, routes => {
      const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'group');
      group.environment_tests = requireFixtureValue(group.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA group: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'keyed_count_values_split_two_consumers',
    'keyed_count_values_split_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const group = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'group');
      group.boundary_tests = requireFixtureValue(group.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`RelA group: ${role} fixture is missing`, 'u'));
  }
});

test('empty RelA resource boundaries are required by their routes', () => {
  for (const operation of ['window_group', 'join', 'analytic']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = [];
    }), new RegExp(`RelA ${operation}: .* fixture is missing`, 'u'));
  }
});

test('supplied Relation selection loses assurance without its fixtures', () => {
  for (const role of [
    'supplied_select_work_workspace_exact_one_short',
    'supplied_relation_chain_two_consumers',
    'supplied_relation_chain_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'select');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA select: reviewed ${role} fixture is missing`, 'u'));
  }
});

test('nest loses its independent empty boundary if the fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'nest');
    route.boundary_tests = [];
  }), /RelA nest: independent empty nest resource evidence is missing/u);
});

test('partitioned top-k loses bounded assurance if either fixture is absent', () => {
  for (const role of [
    'top_k_by_bounded_quantum_and_lifetime',
    'top_k_by_bounded_cancel_cleanup',
    'top_k_by_work_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'top_k_by');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(test =>
        test.role !== role);
    }), new RegExp(`RelA top_k_by: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'top_k_by');
    route.environment_tests = [];
  }), /RelA top_k_by: delivered Host cancellation evidence is missing/u);
});

test('selected top-k proof reuse requires the exact product entrypoint', () => {
  for (const operation of ['top_k', 'top_k_by']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      requireFixtureValue(route.selected_entrypoint).symbol = 'unrelated_execution';
    }), new RegExp(`RelA ${operation}: shared proof reuse lacks an exact common entrypoint`, 'u'));
  }
});

test('row window loses its bounded route when production evidence is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'row_window');
    delete route.selected_entrypoint;
  }), /RelA row_window: bounded selected row-window entrypoint is missing/u);
  for (const role of [
    'row_window_bounded_quantum_output',
    'row_window_exact_output_boundary',
    'row_window_bounded_cancel_cleanup',
    'row_window_bounded_workspace_exact_one_short',
    'row_window_bounded_control_work_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'row_window');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA row_window: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'row_window');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'row_window_in_flight_host_timer');
  }), /RelA row_window: selected_entrypoint in_flight_cancel lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'row_window');
    delete requireFixtureValue(route.resource_assurance).selected_entrypoint.workspace;
  }), /RelA row_window: selected_entrypoint operation needs work and workspace assurance/u);
});

test('unpivot loses its bounded route when production evidence is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'unpivot');
    delete route.selected_entrypoint;
  }), /RelA unpivot: bounded selected unpivot entrypoint is missing/u);
  for (const role of [
    'unpivot_bounded_quantum_output',
    'unpivot_bounded_cancel_cleanup',
    'unpivot_bounded_workspace_exact_one_short',
    'unpivot_bounded_control_work_exact_one_short',
    'unpivot_nonempty_work_workspace_exact_one_short',
    'unpivot_bounded_output_limit',
    'unpivot_captured_chain_two_consumers',
    'unpivot_captured_chain_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'unpivot');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), role === 'unpivot_nonempty_work_workspace_exact_one_short'
      ? /RelA unpivot: selected_entrypoint exact_limit lacks an executable fixture/u
      : new RegExp(`RelA unpivot: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'unpivot_standard_host_two_consumers',
    'unpivot_same_stage_host_two_consumers',
    'unpivot_in_flight_host_timer',
    'unpivot_captured_chain_host_two_consumers',
    'unpivot_retained_chain_host_two_consumers',
    'unpivot_captured_chain_in_flight_host_timer',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'unpivot');
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA unpivot: ${role} fixture is missing`, 'u'));
  }
});

test('unnest loses its bounded route when production evidence is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'unnest');
    delete route.selected_entrypoint;
  }), /RelA unnest: bounded selected unnest entrypoint is missing/u);
  for (const role of [
    'unnest_bounded_quantum_output',
    'unnest_bounded_cancel_cleanup',
    'unnest_bounded_workspace_exact_one_short',
    'unnest_bounded_control_work_exact_one_short',
    'unnest_nonempty_work_workspace_exact_one_short',
    'unnest_bounded_output_limit',
    'unnest_nested_chain_two_consumers',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'unnest');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), role === 'unnest_nonempty_work_workspace_exact_one_short'
      ? /RelA unnest: selected_entrypoint exact_limit lacks an executable fixture/u
      : new RegExp(`RelA unnest: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'unnest_standard_host_two_consumers',
    'unnest_same_stage_host_two_consumers',
    'unnest_in_flight_host_timer',
    'unnest_nested_chain_host_two_consumers',
    'unnest_nested_chain_in_flight_host_timer',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'unnest');
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA unnest: ${role} fixture is missing`, 'u'));
  }
});

test('watermark loses its independent resource boundary with its fixture', () => {
  for (const role of [
    'watermark_fixed_work_workspace_exact_one_short',
    'watermark_selected_work_workspace_exact_one_short',
    'watermark_selected_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'watermark_rows');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA watermark_rows: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'watermark_rows');
    delete route.selected_entrypoint;
  }), /RelA watermark_rows: bounded selected watermark entrypoint is missing/u);
  for (const role of [
    'watermark_fixed_host_two_consumers',
    'watermark_prefix_host_two_consumers',
    'watermark_fixed_in_flight_host_timer',
    'watermark_prefix_in_flight_host_timer',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'watermark_rows');
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA watermark_rows: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'watermark_rows');
    delete requireFixtureValue(route.resource_assurance).selected_entrypoint;
  }), /RelA:watermark_rows:selected_entrypoint: assured production claim lacks its exact route proofs/u);
});

test('json pick loses its independent resource boundary with its fixture', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'json_pick');
    route.boundary_tests = [];
  }), /RelA json_pick: independent json pick resource evidence is missing/u);
});

test('json pick selected route loses evidence when a fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'json_pick');
    delete route.selected_entrypoint;
  }), /RelA json_pick: bounded selected json pick entrypoint is missing/u);
  for (const role of [
    'json_pick_selected_work_workspace_exact_one_short',
    'json_pick_completed_work_workspace_exact_one_short',
    'json_pick_selected_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'json_pick');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA json_pick: ${role} fixture is missing`, 'u'));
  }
  for (const role of [
    'json_pick_host_two_consumers',
    'json_pick_same_stage_host_two_consumers',
    'json_pick_in_flight_host_timer',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'json_pick');
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA json_pick: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'json_pick');
    delete requireFixtureValue(route.resource_assurance).selected_entrypoint;
  }), /RelA:json_pick:selected_entrypoint: assured production claim lacks its exact route proofs/u);
});

test('dedupe loses its independent resource boundary with its fixture', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'dedupe_rows');
    route.boundary_tests = [];
  }), /RelA dedupe_rows: independent dedupe resource evidence is missing/u);
});

test('bounded dedupe assurance requires reached limits and Host cancellation', () => {
  const dedupe = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, entry =>
    entry.family === 'RelA' && entry.operation === 'dedupe_rows');
  assert.match(run(undefined, routes => {
    dedupe(routes).boundary_tests = requireFixtureValue(dedupe(routes).boundary_tests).filter(
      item => item.role !== 'dedupe_bounded_work_workspace_exact_one_short',
    );
  }), /RelA dedupe_rows: selected_entrypoint exact_limit lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    dedupe(routes).environment_tests = [];
  }), /RelA dedupe_rows: selected_entrypoint in_flight_cancel lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    delete requireFixtureValue(dedupe(routes).resource_assurance).ordinary_entrypoint;
  }), /RelA:dedupe_rows:ordinary_entrypoint: assured production claim lacks its exact route proofs/u);
});

test('generated sequence operators reject missing fixed work evidence', () => {
  for (const operation of ['group', 'pivot', 'unpivot', 'unnest']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = [];
    }), new RegExp(`RelA ${operation}: fixed sequence work evidence is missing`, 'u'));
  }
});

test('lag loses its schema workspace boundary when the fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'lag');
    route.boundary_tests = [];
  }), /RelA lag: lag schema workspace evidence is missing/u);
});

test('selected lag assurance requires its route-specific evidence', () => {
  for (const role of [
    'lag_selected_work_exact_one_short',
    'lag_selected_workspace_exact_one_short',
    'lag_selected_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'lag');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), /RelA lag: selected_entrypoint .* lacks an executable fixture/u,
    role);
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'lag');
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
      item.role !== 'lag_selected_in_flight_host_timer');
  }), /RelA lag: selected_entrypoint in_flight_cancel lacks an executable fixture/u);
});

test('window and set routes lose schema workspace evidence without fixtures', () => {
  for (const operation of ['row_window', 'except', 'intersect']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = [];
    }), new RegExp(`RelA ${operation}: empty schema workspace evidence is missing`, 'u'));
  }
});

test('reshape and window routes reject missing pre-admission evidence', () => {
  for (const operation of ['row_window', 'unpivot', 'unnest']) {
    const roles = [`${operation}_input_index_pre_admission`];
    if (operation !== 'row_window') {
      roles.push(`${operation}_empty_schema_workspace_exact_one_short`);
    }
    for (const role of roles) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
          entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
          item.role !== role);
      }), new RegExp(`RelA ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
});



test('vector expressions lose their operation boundary when evidence is removed', () => {
  for (const operation of ['vector_score', 'vector_concat']) {
    for (const role of [
      `${operation}_derive_work_workspace_exact_one_short`,
      `${operation}_derive_cancel_cleanup`,
    ]) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry =>
          entry.family === 'VecAExpression' && entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
          item.role !== role);
      }), new RegExp(`VecAExpression ${operation}: vector expression boundary evidence is missing`, 'u'));
    }
  }
});

test('ranking loses bounded assembly evidence when its fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'ranking_bounded_record_output_cancel_cleanup');
  }), /VecA merge_rankings: bounded ranking assembly fixture is missing/u);
});

test('ranking assurance requires provider limits and Host cancellation', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'ranking_provider_work_workspace_exact_one_short');
  }), /VecA merge_rankings: entrypoint exact_limit lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    route.environment_tests = [];
  }), /VecA merge_rankings: entrypoint in_flight_cancel lacks an executable fixture/u);
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'merge_rankings');
    delete requireFixtureValue(route.resource_assurance).entrypoint;
  }), /VecA:merge_rankings:entrypoint: assured production claim lacks its exact route proofs/u);
});

test('graph matching loses control work evidence when either fixture is removed', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_control_work_exact_one_short`);
    }), new RegExp(`SGA ${operation}: match control work evidence is missing`, 'u'));
  }
});





test('graph matcher assurance requires its exact bounded provider call', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      requireFixtureValue(route.dispatch).marker = '@sga.start_graph_bounds(';
    }), new RegExp(`SGA ${operation}: assured matcher provider loses execution limits`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      delete requireFixtureValue(route.resource_assurance).entrypoint;
    }), new RegExp(`SGA:${operation}:entrypoint: assured production claim lacks its exact route proofs`, 'u'));
  }
});

test('selected graph match loses assurance without its view proof or Host stop', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_view_exact_one_short_cancel_cleanup`);
    }), new RegExp(`SGA ${operation}: selected_entrypoint exact_limit lacks an executable fixture`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== `${operation}_view_host_in_flight_cancel`);
    }), new RegExp(`SGA ${operation}: selected_entrypoint in_flight_cancel lacks an executable fixture`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      delete requireFixtureValue(route.resource_assurance).selected_entrypoint;
    }), new RegExp(`SGA:${operation}:selected_entrypoint: assured production claim lacks its exact route proofs`, 'u'));
  }
});

test('graph matching loses identity workspace evidence when either fixture is removed', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_identity_workspace_exact_one_short`);
    }), new RegExp(`SGA ${operation}: match identity workspace evidence is missing`, 'u'));
  }
});

test('graph matching requires bounded long-key comparison evidence', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_long_text_compare_cancel_cleanup`);
    }), new RegExp(`SGA ${operation}: bounded long-key comparison evidence is missing`, 'u'));
  }
});

test('graph matcher variants require product and predicate boundary evidence', () => {
  for (const operation of ['match_nodes', 'match_edges']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_predicate_workspace_exact_one_short`);
    }), new RegExp(`SGA ${operation}: predicate workspace evidence is missing`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_predicate_work_exact_one_short`);
    }), new RegExp(`SGA ${operation}: predicate work evidence is missing`, 'u'));
    for (const role of [
      `${operation}_literal_host_two_consumers`,
      `${operation}_predicate_host_two_consumers`,
      `${operation}_predicate_host_in_flight_cancel`,
      ...(operation === 'match_edges'
        ? ['match_edges_literal_host_in_flight_cancel'] : []),
    ]) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
          entry.operation === operation);
        route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
          item.role !== role);
      }), new RegExp(`SGA ${operation}: ${role} Host fixture is missing`, 'u'));
    }
  }
});

test('edge matching loses bounded type-index evidence without its fixture', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'match_edges');
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
      item.role !== 'match_edges_type_index_quantum_workspace_cancel');
  }), /SGA match_edges: bounded type-index evidence is missing/u);
});



test('current TRAIL variants require work workspace and stop custody evidence', () => {
  for (const [operation, role, diagnostic] of [
    ['traverse', 'traverse_variant_work_exact_one_short',
      /SGA traverse: traversal work evidence is missing/u],
    ['traverse', 'traverse_variant_workspace_exact_one_short',
      /SGA traverse: traversal work evidence is missing/u],
    ['traverse', 'traverse_variant_cancel_cleanup',
      /SGA traverse: traversal work evidence is missing/u],
    ['traverse', 'path_emit_control_work_ceiling',
      /SGA traverse: traversal work evidence is missing/u],
  ] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), diagnostic);
  }
});




test('resource summary rejects stale route counts', () => {
  const gaps = readFileSync(join(
    root, 'docs/reviews/2026-09-19-sga-veca-tea-local-gaps.md',
  ), 'utf8');
  const row = /^(\| Path-scoped work\/workspace assurance \| )(\d+)( \|)$/mu;
  assert.match(gaps, row);
  const stale = gaps.replace(row, (_, prefix, count, suffix) =>
    `${prefix}${Number(count) + 1}${suffix}`);
  assert.notEqual(stale, gaps);
  assert.match(
    run(undefined, undefined, ['--check-summary'], stale),
    /resource gaps ledger summary is stale/,
  );
});

test('sequence loses assurance without its independent work fixture', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'sequence');
    route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(test =>
      test.role !== 'sequence_work_exact_one_short');
  }), /TEA sequence: entrypoint operation work lacks an executable fixture/u);
});

test('Events projection loses its boundary evidence when the fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
      entry.operation === 'events');
    route.boundary_tests = [];
  }), /Bridge events: Events projection boundary fixture is missing/u);
});

test('Vectors projection loses its boundary evidence when the fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
      entry.operation === 'vectors');
    route.boundary_tests = [];
  }), /Bridge vectors: Vectors projection boundary fixture is missing/u);
});

test('reverse Bridge routes require delivered Host cancellation evidence', () => {
  for (const [operation, label] of [
    ['events', 'Events'],
    ['vectors', 'Vectors'],
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
        entry.operation === operation);
      route.environment_tests = [];
    }), new RegExp(`Bridge ${operation}: ${label} projection Host cancellation fixture is missing`, 'u'));
  }
});

test('sequence retains product cancellation and cleanup evidence', () => {
  for (const role of [
    'sequence_quantum_one_output_and_cleanup',
    'sequence_in_flight_cancel_cleanup',
    'sequence_output_limit_cleanup',
    'sequence_column_resolution_work_independent_exact_one_short',
    'sequence_wide_init_cancel_cleanup',
    'sequence_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'sequence');
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA sequence: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'sequence');
    route.environment_tests = [];
  }), /TEA sequence: sequence_host_in_flight_cancel fixture is missing/);
});

test('session Events view retains exact limits and delivered cancellation', () => {
  const role = 'session_view_work_workspace_exact_one_short';
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry =>
      entry.family === 'TEA' && entry.operation === 'session');
    session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
      item.role !== role);
  }), /TEA session: view_entrypoint exact_limit lacks an executable fixture/);
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry =>
      entry.family === 'TEA' && entry.operation === 'session');
    session.environment_tests = [];
  }), /TEA session: view_entrypoint in_flight_cancel lacks an executable fixture/);
  for (const dimension of ['work', 'workspace'] as const) {
    for (const limit of ['exact_limit', 'one_short_limit'] as const) {
      assert.match(run(undefined, routes => {
        const session = requireFixtureEntry(routes.routes, entry =>
          entry.family === 'TEA' && entry.operation === 'session');
        delete requireFixtureValue(requireFixtureValue(session.resource_assurance).view_entrypoint[dimension])[limit];
      }), new RegExp(
        `TEA session: view_entrypoint operation ${dimension} needs exact and one-short proofs`,
      ));
    }
  }
});

test('fused session retains distinct limits and delivered cancellation', () => {
  for (const role of [
    'session_control_work_exact_one_short',
    'session_output_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const session = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'TEA' && entry.operation === 'session');
      session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
        item.role !== role);
    }), /TEA session: entrypoint .* lacks an executable fixture/u);
  }
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry =>
      entry.family === 'TEA' && entry.operation === 'session');
    session.environment_tests = requireFixtureValue(session.environment_tests).filter(item =>
      item.role !== 'session_host_timer');
  }), /TEA session: entrypoint in_flight_cancel lacks an executable fixture/u);
});

test('session Relation path retains separate Host and resource evidence', () => {
  const role = 'session_relation_work_workspace_exact_one_short';
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry =>
      entry.family === 'TEA' && entry.operation === 'session');
    session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
      item.role !== role);
  }), /TEA session: relation_entrypoint exact_limit lacks an executable fixture/);
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry =>
      entry.family === 'TEA' && entry.operation === 'session');
    session.environment_tests = requireFixtureValue(session.environment_tests).filter(item =>
      item.role !== 'session_relation_retained_chain_stop');
  }), /TEA session: relation_entrypoint in_flight_cancel lacks an executable fixture/);
  for (const dimension of ['work', 'workspace'] as const) {
    for (const limit of ['exact_limit', 'one_short_limit'] as const) {
      assert.match(run(undefined, routes => {
        const session = requireFixtureEntry(routes.routes, entry =>
          entry.family === 'TEA' && entry.operation === 'session');
        delete requireFixtureValue(requireFixtureValue(session.resource_assurance).relation_entrypoint[dimension])[limit];
      }), new RegExp(
        `TEA session: relation_entrypoint operation ${dimension} needs exact and one-short proofs`,
      ));
    }
  }
});

test('temporal joins retain delivered Host cancellation evidence', () => {
  for (const operation of ['interval_join', 'asof_join']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === operation);
      route.environment_tests = [];
    }), new RegExp(`TEA ${operation}: ${operation}_host_in_flight_cancel fixture is missing`, 'u'));
  }
});

test('temporal joins retain exact output workspace evidence', () => {
  for (const [operation, prefix] of [
    ['interval_join', 'interval'],
    ['asof_join', 'asof'],
  ]) {
    const role = `${prefix}_output_workspace_exact_one_short`;
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA ${operation}: ${role} fixture is missing`, 'u'));
  }
});

test('temporal joins retain work and kernel cleanup evidence', () => {
  for (const [operation, prefix] of [
    ['interval_join', 'interval'],
    ['asof_join', 'asof'],
  ]) {
    for (const role of [
      `${prefix}_work_exact_one_short`,
      `${prefix}_kernel_cancel_cleanup`,
    ]) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
          entry.operation === operation);
        route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
          item.role !== role);
      }), new RegExp(`TEA ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
});

test('time-series output and Host cancellation evidence must remain bound', () => {
  assert.match(run(undefined, routes => {
    const series = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'time_series');
    series.boundary_tests = requireFixtureValue(series.boundary_tests).filter(item =>
      item.role !== 'time_series_output_exact_one_short_and_finish_work');
  }), /TEA time_series: time_series_output_exact_one_short_and_finish_work fixture is missing/);
  assert.match(run(undefined, routes => {
    const series = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'time_series');
    series.boundary_tests = requireFixtureValue(series.boundary_tests).filter(item =>
      item.role !== 'time_series_output_value_work_exact_one_short');
  }), /TEA time_series: time_series_output_value_work_exact_one_short fixture is missing/);
  for (const role of [
    'time_series_control_work_exact_one_short',
    'time_series_schema_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const series = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'time_series');
      series.boundary_tests = requireFixtureValue(series.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA time_series: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const series = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'time_series');
    series.environment_tests = [];
  }), /TEA time_series: time_series_host_timer fixture is missing/);
});

test('session initialization and Host timer evidence must remain executable', () => {
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'session');
    session.boundary_tests = [];
  }), /TEA session: session_incremental_initialization_cancel_cleanup fixture is missing/);
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'session');
    session.environment_tests = [];
  }), /TEA session: session_host_timer fixture is missing/);
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'session');
    session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
      item.role !== 'session_control_work_exact_one_short');
  }), /TEA session: session_control_work_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'session');
    session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
      item.role !== 'session_output_workspace_exact_one_short');
  }), /TEA session: session_output_workspace_exact_one_short fixture is missing/);
  for (const role of [
    'session_relation_work_workspace_exact_one_short',
    'session_view_work_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'session');
      session.boundary_tests = requireFixtureValue(session.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA session: ${role} fixture is missing`, 'u'));
  }
  for (const source of ['relation_entrypoint', 'view_entrypoint'] as const) {
    assert.match(run(undefined, routes => {
      const session = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'session');
      delete session[source];
    }), /TEA session: all three session source entrypoints must be registered/);
  }
});

test('dedupe initialization and Host timer evidence must remain executable', () => {
  assert.match(run(undefined, routes => {
    const dedupe = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'dedupe_events');
    dedupe.boundary_tests = requireFixtureValue(dedupe.boundary_tests).filter(item =>
      item.role !== 'dedupe_incremental_initialization_cancel_cleanup');
  }), /TEA dedupe_events: dedupe_incremental_initialization_cancel_cleanup fixture is missing/);
  assert.match(run(undefined, routes => {
    const dedupe = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'dedupe_events');
    dedupe.environment_tests = [];
  }), /TEA dedupe_events: dedupe_host_timer fixture is missing/);
  for (const role of [
    'dedupe_control_work_exact_one_short',
    'dedupe_output_workspace_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const dedupe = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'dedupe_events');
      dedupe.boundary_tests = requireFixtureValue(dedupe.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`TEA dedupe_events: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const dedupe = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'dedupe_events');
    delete requireFixtureValue(requireFixtureValue(dedupe.resource_assurance).entrypoint.work).one_short_limit;
  }), /TEA dedupe_events: entrypoint operation work needs exact and one-short proofs/);
  assert.match(run(undefined, routes => {
    const dedupe = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'dedupe_events');
    delete requireFixtureValue(dedupe.path_assurance).entrypoint;
  }), /TEA dedupe_events: work, workspace, and lifecycle assurance is missing/);
});

test('watermark resource and Host evidence must remain executable', () => {
  assert.match(run(undefined, routes => {
    const watermark = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'watermark_events');
    watermark.boundary_tests = requireFixtureValue(watermark.boundary_tests).filter(item =>
      item.role !== 'watermark_control_work_exact_one_short');
  }), /TEA watermark_events: watermark_control_work_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const watermark = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'watermark_events');
    watermark.boundary_tests = requireFixtureValue(watermark.boundary_tests).filter(item =>
      item.role !== 'watermark_empty_finish_work_exact_one_short');
  }), /TEA watermark_events: watermark_empty_finish_work_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const watermark = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'watermark_events');
    watermark.environment_tests = [];
  }), /TEA watermark_events: watermark_host_timer fixture is missing/);
  assert.match(run(undefined, routes => {
    const watermark = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'watermark_events');
    delete requireFixtureValue(requireFixtureValue(watermark.resource_assurance).entrypoint.workspace).one_short_limit;
  }), /TEA watermark_events: entrypoint operation workspace needs exact and one-short proofs/);
  assert.match(run(undefined, routes => {
    const watermark = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'watermark_events');
    delete requireFixtureValue(watermark.path_assurance).entrypoint;
  }), /TEA watermark_events: work, workspace, and lifecycle assurance is missing/);
});

test('event window work, workspace, and Host evidence must remain executable', () => {
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    requireFixtureEntry(window.boundary_tests, item =>
      item.role === 'window_control_work_exact_one_short').fixture =
      'missing-window-control-work';
  }), /TEA window_events: missing operation boundary fixture missing-window-control-work/);
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    window.boundary_tests = requireFixtureValue(window.boundary_tests).filter(item =>
      item.role !== 'window_workspace_exact_one_short');
  }), /TEA window_events: window_workspace_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    window.boundary_tests = requireFixtureValue(window.boundary_tests).filter(item =>
      item.role !== 'window_empty_finish_work_exact_one_short');
  }), /TEA window_events: window_empty_finish_work_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    window.environment_tests = requireFixtureValue(window.environment_tests).filter(item =>
      item.role !== 'window_sliding_host_timer');
  }), /TEA window_events: window_sliding_host_timer fixture is missing/);
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    delete requireFixtureValue(requireFixtureValue(window.resource_assurance).entrypoint.workspace).one_short_limit;
  }), /TEA window_events: entrypoint operation workspace needs exact and one-short proofs/);
  assert.match(run(undefined, routes => {
    const window = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
      entry.operation === 'window_events');
    delete requireFixtureValue(window.path_assurance).entrypoint;
  }), /TEA window_events: fixed and sliding work, workspace, and lifecycle assurance is missing/);
});

test('global top-k loses its bounded ordinary evidence when removed', () => {
  assert.match(run(undefined, routes => {
    const topK = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'top_k');
    requireFixtureEntry(topK.boundary_tests, item =>
      item.role === 'top_k_work_workspace_exact_one_short').fixture =
      'missing-top-k-boundary';
  }), /RelA top_k: missing operation boundary fixture missing-top-k-boundary/);
  assert.match(run(undefined, routes => {
    const topK = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'top_k');
    topK.environment_tests = [];
  }), /RelA top_k: ordinary_entrypoint in_flight_cancel lacks an executable fixture/);
});




test('vector normalization retains its bounded production evidence', () => {
  for (const role of [
    'normalize_control_work_exact_one_short',
    'normalize_workspace_exact',
    'normalize_workspace_one_short',
    'normalize_kernel_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'normalize_vectors');
      normalize.boundary_tests = requireFixtureValue(normalize.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`VecA normalize_vectors: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'normalize_vectors');
    normalize.environment_tests = [];
  }), /VecA normalize_vectors: bounded Host cancellation assurance is missing/);
  assert.match(run(undefined, routes => {
    const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'normalize_vectors');
    delete requireFixtureValue(requireFixtureValue(normalize.resource_assurance).entrypoint.work).one_short_limit;
  }), /VecA normalize_vectors: entrypoint operation work needs exact and one-short proofs/);
});

test('vector scoring retains its bounded production evidence', () => {
  for (const role of [
    'score_empty_work_exact_one_short',
    'score_record_work_exact_one_short',
    'score_workspace_exact',
    'score_workspace_one_short',
    'score_kernel_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const score = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'score_vectors');
      score.boundary_tests = requireFixtureValue(score.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`VecA score_vectors: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const score = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'score_vectors');
    score.environment_tests = [];
  }), /VecA score_vectors: bounded Host cancellation assurance is missing/);
  assert.match(run(undefined, routes => {
    const score = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'score_vectors');
    delete requireFixtureValue(requireFixtureValue(score.resource_assurance).entrypoint.workspace).exact_limit;
  }), /VecA score_vectors: entrypoint operation workspace needs exact and one-short proofs/);
});

test('vector pooling retains its bounded production evidence', () => {
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    delete pool.relation_entrypoint;
  }), /VecA pool_vectors: Relation input entrypoint is missing/);
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    delete pool.additional_dispatch;
  }), /VecA pool_vectors: Relation input entrypoint is missing/);
  for (const role of [
    'pool_relation_work_exact_one_short',
    'pool_relation_workspace_exact_one_short',
    'pool_relation_kernel_cancel_cleanup',
    'pool_empty_work_exact_one_short',
    'pool_record_work_exact_one_short',
    'pool_workspace_exact',
    'pool_workspace_one_short',
    'pool_kernel_cancel_cleanup',
    'pool_relation_host_two_consumers',
    'pool_relation_composite_identity',
  ]) {
    assert.match(run(undefined, routes => {
      const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'pool_vectors');
      pool.boundary_tests = requireFixtureValue(pool.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`VecA pool_vectors: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    pool.environment_tests = [];
  }), /VecA pool_vectors: direct and Relation Host cancellation assurances are required/);
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    pool.environment_tests = requireFixtureValue(pool.environment_tests).filter(item =>
      item.role !== 'pool_relation_host_in_flight_cancel');
  }), /VecA pool_vectors: direct and Relation Host cancellation assurances are required/);
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    delete requireFixtureValue(pool.resource_assurance).relation_entrypoint;
  }), /VecA pool_vectors: direct and Relation work\/workspace assurances are required/);
  assert.match(run(undefined, routes => {
    const pool = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'pool_vectors');
    delete requireFixtureValue(requireFixtureValue(pool.resource_assurance).entrypoint.workspace).one_short_limit;
  }), /VecA pool_vectors: entrypoint operation workspace needs exact and one-short proofs/);
});

test('temporal joins require their production resource assurance', () => {
  for (const operation of ['interval_join', 'asof_join']) {
    assert.match(run(undefined, routes => {
      const join = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === operation);
      delete requireFixtureValue(join.path_assurance).entrypoint;
    }), new RegExp(`TEA ${operation}: bounded join production assurance is missing`, 'u'));
    assert.match(run(undefined, routes => {
      const join = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === operation);
      delete requireFixtureValue(join.resource_assurance).entrypoint;
    }), new RegExp(`TEA ${operation}: bounded join production assurance is missing`, 'u'));
    assert.match(run(undefined, routes => {
      const join = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === operation);
      delete requireFixtureValue(requireFixtureValue(join.resource_assurance).entrypoint.work).one_short_limit;
    }), new RegExp(`TEA ${operation}: entrypoint operation work needs exact and one-short proofs`, 'u'));
  }
});

test('as-of join requires each long text comparison proof', () => {
  for (const role of [
    'asof_long_text_key_cancel_cleanup',
    'asof_long_text_identity_cancel_cleanup',
    'asof_long_text_tie_cancel_cleanup',
    'asof_long_text_result_order',
  ]) {
    assert.match(run(undefined, routes => {
      const join = requireFixtureEntry(routes.routes, entry => entry.family === 'TEA' &&
        entry.operation === 'asof_join');
      join.boundary_tests = requireFixtureValue(join.boundary_tests).filter(fixture =>
        fixture.role !== role);
    }), new RegExp(`TEA asof_join: ${role} fixture is missing`, 'u'));
  }
});

test('nearest retains its fused Relation production entrypoint', () => {
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    delete nearest.relation_entrypoint;
  }), /VecA nearest: fused Relation input entrypoint is missing/);
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    delete nearest.additional_dispatch;
  }), /VecA nearest: fused Relation input entrypoint is missing/);
  for (const role of [
    'nearest_direct_relation_work_exact_one_short',
    'nearest_direct_relation_workspace_exact_one_short',
    'nearest_direct_relation_cleanup',
    'nearest_work_exact',
    'nearest_work_one_short',
    'nearest_workspace_exact_one_short',
    'nearest_kernel_initialization_cancel_cleanup',
    'nearest_relation_work_exact',
    'nearest_relation_work_one_short',
    'nearest_relation_workspace_exact_one_short',
    'nearest_relation_kernel_cancel_cleanup',
    'nearest_mixed_carrier_relation_host',
    'nearest_relation_roles_host',
  ]) {
    assert.match(run(undefined, routes => {
      const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
        entry.operation === 'nearest');
      nearest.boundary_tests = requireFixtureValue(nearest.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`VecA nearest: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    nearest.environment_tests = [];
  }), /VecA nearest: direct and fused Relation Host cancellation fixtures are required/);
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    nearest.environment_tests = requireFixtureValue(nearest.environment_tests).filter(item =>
      item.role !== 'nearest_fused_relation_host_in_flight_cancel');
  }), /VecA nearest: direct and fused Relation Host cancellation fixtures are required/);
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    delete requireFixtureValue(nearest.resource_assurance).entrypoint;
  }), /VecA nearest: direct Relation resource assurance is missing/);
  assert.match(run(undefined, routes => {
    const nearest = requireFixtureEntry(routes.routes, entry => entry.family === 'VecA' &&
      entry.operation === 'nearest');
    delete requireFixtureValue(nearest.resource_assurance).relation_entrypoint;
  }), /VecA nearest: fused Relation resource assurance is missing/);
});

for (const operation of ['node_rows', 'edge_rows', 'to_events', 'to_vectors']) {
  test(`${operation} loses its Bridge boundary record when removed`, () => {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
        entry.operation === operation);
      route.boundary_tests = [];
    }), new RegExp(`Bridge ${operation}: ${operation}_work_workspace_exact_one_short_and_kernel_cancel_cleanup fixture is missing`));
  });
  test(`${operation} loses delivered cancellation assurance when removed`, () => {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
        entry.operation === operation);
      route.environment_tests = [];
    }), new RegExp(`Bridge ${operation}: delivered Bridge cancellation assurance is missing`));
  });
  test(`${operation} needs exact work and workspace on its Bridge path`, () => {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
        entry.operation === operation);
      delete requireFixtureValue(requireFixtureValue(route.resource_assurance).entrypoint.work).one_short_limit;
    }), new RegExp(`Bridge ${operation}: entrypoint operation work needs exact and one-short proofs`));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'Bridge' &&
        entry.operation === operation);
      delete requireFixtureValue(route.resource_assurance).entrypoint.workspace;
    }), new RegExp(`Bridge ${operation}: entrypoint operation needs work and workspace assurance`));
  });
}

test('append loses its boundary record when exact resource evidence is removed', () => {
  for (const [field, roles] of [
    ['boundary_tests', ['append_chain_two_consumers', 'append_chain_cancel_cleanup',
      'append_chain_work_workspace_exact_one_short',
      'append_receiving_metadata_limits', 'append_receiving_metadata_handoff']],
    ['environment_tests', ['append_chain_timer', 'append_chain_publication',
      'append_receiving_metadata_public']],
  ] as const) {
    for (const role of roles) {
      assert.match(run(undefined, routes => {
        const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
          entry.operation === 'append');
        append[field] = requireFixtureValue(append[field]).filter(item => item.role !== role);
      }), new RegExp(`RelA append: ${role} fixture is missing`, 'u'));
    }
  }
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    append.boundary_tests = requireFixtureValue(append.boundary_tests).filter(item =>
      item.role !== 'append_work_workspace_exact_one_short');
  }), /RelA append: append_work_workspace_exact_one_short fixture is missing/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    requireFixtureEntry(append.boundary_tests, item =>
      item.role === 'append_self_occurrence_reclamation').fixture =
      'missing-append-self-occurrence';
  }), /RelA append: missing operation boundary fixture missing-append-self-occurrence/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    delete append.external_input_entrypoint;
  }), /RelA append: bounded external append provider is missing/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    append.boundary_tests = requireFixtureValue(append.boundary_tests).filter(item =>
      item.role !== 'append_external_cancel_cleanup');
  }), /RelA append: append_external_cancel_cleanup fixture is missing/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    append.environment_tests = [];
  }), /RelA append: external_input_entrypoint in_flight_cancel lacks an executable fixture/);
});

test('same-stage append needs its bounded provider and delivered timer', () => {
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    delete append.same_stage_entrypoint;
  }), /RelA append: bounded same-stage append provider is missing/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    append.environment_tests = requireFixtureValue(append.environment_tests).filter(item =>
      item.role !== 'append_same_stage_node_timer_cancel_cleanup');
  }), /RelA append: same-stage append timer evidence is missing/);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    delete requireFixtureValue(append.resource_assurance).same_stage_entrypoint;
  }), /RelA:append:same_stage_entrypoint: assured production claim lacks its exact route proofs/u);
  assert.match(run(undefined, routes => {
    const append = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'append');
    append.shared_proof_reuse = [];
  }), /RelA append: append_external_work_workspace_exact_one_short is reused across production paths/u);
});

test('same-stage cross join needs its provider and two consumers', () => {
  assert.match(run(undefined, routes => {
    const cross = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    delete cross.same_stage_entrypoint;
  }), /RelA cross_join: bounded same-stage cross join evidence is missing/);
  assert.match(run(undefined, routes => {
    const cross = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    cross.boundary_tests = requireFixtureValue(cross.boundary_tests).filter(item =>
      item.role !== 'direct_product_host_two_consumers');
  }), /RelA cross_join: bounded same-stage cross join evidence is missing/);
  assert.match(run(undefined, routes => {
    const cross = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    delete requireFixtureValue(cross.resource_assurance).same_stage_entrypoint;
  }), /RelA:cross_join:same_stage_entrypoint: assured production claim lacks its exact route proofs/u);
  assert.match(run(undefined, routes => {
    const cross = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    cross.shared_proof_reuse = [];
  }), /RelA cross_join: external_product_work_exact_one_short is reused across production paths/u);
});

test('VecA row expressions retain bounded and delivered-cancel proofs', () => {
  for (const operation of ['vector_score', 'vector_concat']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'VecAExpression' &&
        entry.operation === operation);
      route.environment_tests = [];
    }), new RegExp(`VecAExpression ${operation}: entrypoint in_flight_cancel lacks an executable fixture`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'VecAExpression' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_derive_work_workspace_exact_one_short`);
    }), new RegExp(`VecAExpression ${operation}: entrypoint exact_limit lacks an executable fixture`, 'u'));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'VecAExpression' &&
        entry.operation === operation);
      delete requireFixtureValue(route.resource_assurance).entrypoint;
    }), new RegExp(`VecAExpression:${operation}:entrypoint: assured production claim lacks its exact route proofs`, 'u'));
  }
});

test('binary receivers need their input admission fixtures', () => {
  for (const [operation, role] of [
    ['append', 'append_external_input_value_exact_one_short'],
    ['append', 'append_external_host_receiving_input_limit'],
    ['append', 'append_external_host_input_cancel_cleanup'],
    ['append', 'append_external_nested_input_cancel_cleanup'],
    ['cross_join', 'external_product_input_value_exact_one_short'],
    ['cross_join', 'external_product_host_receiving_input_limit'],
    ['cross_join', 'external_product_host_input_cancel_cleanup'],
    ['cross_join', 'external_product_self_input_occurrences'],
    ['cross_join', 'external_product_empty_output_input_admission'],
    ['cross_join', 'external_product_empty_singleton_quantum'],
    ['cross_join', 'external_product_long_text_quantum'],
    ['cross_join', 'external_product_utf8_input_exact_one_short'],
    ['cross_join', 'external_product_input_cancel_cleanup'],
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA ${operation}: (?:reviewed )?${role} fixture is missing`));
  }
  assert.match(run(undefined, routes => {
    const cross = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    cross.environment_tests = requireFixtureValue(cross.environment_tests).filter(item =>
      item.role !== 'external_product_empty_right_admission_timer_cancel_cleanup');
  }), /RelA cross_join: empty-right admission timer fixture is missing/);
});

test('distinct resource evidence covers full-row and keyed forms', () => {
  for (const role of [
    'distinct_unkeyed_workspace_exact_one_short',
    'distinct_unkeyed_work_exact_one_short',
    'distinct_keyed_workspace_exact_one_short',
    'distinct_keyed_work_exact_one_short',
  ]) {
    assert.match(run(undefined, routes => {
      const distinct = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'RelA' && entry.operation === 'distinct');
      distinct.boundary_tests = requireFixtureValue(distinct.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA distinct: ${role} fixture is missing`));
  }
});

test('adjacent row comparisons retain bounded cancellation evidence', () => {
  for (const [operation, role] of [
    ['distinct', 'distinct_adjacent_long_key_cancel_cleanup'],
    ['assert_rows', 'assert_unique_adjacent_long_key_cancel_cleanup'],
  ]) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry =>
        entry.family === 'RelA' && entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(
      `RelA ${operation}: (?:selected |reviewed )?${role} fixture is missing`,
    ));
  }
});

test('zero-input values bind their bounded production provider', () => {
  assert.match(run(undefined, routes => {
    const values = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    delete values.zero_input_entrypoint;
  }), /RelA values: bounded zero-input Values route lacks its production evidence/);
  assert.match(run(undefined, routes => {
    const values = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.boundary_tests = requireFixtureValue(values.boundary_tests).filter(item =>
      item.role !== 'zero_input_cancel_cleanup');
  }), /RelA values: bounded zero-input Values route lacks its production evidence/);
  assert.match(run(undefined, routes => {
    const values = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    requireFixtureValue(values.environment_tests)[0].fixture = 'missing-values-timer';
  }), /RelA values: missing environment fixture missing-values-timer/);
});

test('same-stage values derive needs its connected cancellation fixture', () => {
  assert.match(run(undefined, routes => {
    const values = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.environment_tests = requireFixtureValue(values.environment_tests).filter(item =>
      item.role !== 'zero_input_derive_timer_cancel_cleanup');
  }), /RelA values: same-stage derive timer evidence is missing/);
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    derive.boundary_tests = requireFixtureValue(derive.boundary_tests).filter(item =>
      item.role !== 'same_stage_values_derive_two_consumers');
  }), /RelA derive: same-stage values derive evidence is missing/);
});

test('resource gate requires mixed-stage values execution evidence', () => {
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.boundary_tests = requireFixtureValue(values.boundary_tests).filter(item =>
      item.role !== 'zero_input_mixed_stage_two_consumers');
  }), /RelA values: bounded zero-input Values route lacks its production evidence/);
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.environment_tests = requireFixtureValue(values.environment_tests).filter(item =>
      item.role !== 'zero_input_mixed_stage_timer_cancel_cleanup');
  }), /RelA values: mixed-stage timer cancellation fixture is missing/);
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.boundary_tests = requireFixtureValue(values.boundary_tests).filter(item =>
      item.role !== 'zero_input_sort_take_two_consumers');
  }), /RelA values: bounded zero-input Values route lacks its production evidence/);
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.environment_tests = requireFixtureValue(values.environment_tests).filter(item =>
      item.role !== 'zero_input_sort_timer_cancel_cleanup');
  }), /RelA values: mixed-stage timer cancellation fixture is missing/);
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.boundary_tests = requireFixtureValue(values.boundary_tests).filter(item =>
      item.role !== 'zero_input_unique_two_consumers');
  }), /RelA values: bounded zero-input Values route lacks its production evidence/);
  assert.match(run(undefined, value => {
    const values = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'values');
    values.environment_tests = requireFixtureValue(values.environment_tests).filter(item =>
      item.role !== 'zero_input_unique_timer_cancel_cleanup');
  }), /RelA values: mixed-stage timer cancellation fixture is missing/);
});

test('selected projection loses its resource proof when the fixture is removed', () => {
  assert.match(run(undefined, routes => {
    const select = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    requireFixtureEntry(select.boundary_tests, item =>
      item.role === 'select_workspace_exact_one_short').fixture =
      'missing-selected-projection-resources';
  }), /RelA select: missing operation boundary fixture missing-selected-projection-resources/);
});

test('same-stage values cancellation resolves to its managed fixture', () => {
  assert.match(run(undefined, routes => {
    const crossJoin = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    requireFixtureEntry(crossJoin.boundary_tests, item =>
      item.role === 'same_stage_values_kernel_cancel_cleanup').fixture =
      'missing-values-kernel-stop';
  }), /RelA cross_join: missing operation boundary fixture missing-values-kernel-stop/);
});

test('external cross join binds its provider and bounded fixtures', () => {
  assert.match(run(undefined, routes => {
    const crossJoin = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    requireFixtureValue(crossJoin.external_input_entrypoint).symbol = 'missing_cross_join_provider';
  }), /RelA cross_join: production entrypoint symbol is missing/);
  assert.match(run(undefined, routes => {
    const crossJoin = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    requireFixtureEntry(crossJoin.boundary_tests, item =>
      item.role === 'external_product_host_in_flight_cancel_cleanup').fixture =
      'missing-external-cross-join-cancel';
  }), /RelA cross_join: missing operation boundary fixture missing-external-cross-join-cancel/);
});

test('selected filter retains its shared expression accounting rule', () => {
  assert.match(run(undefined, routes => {
    const filter = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    delete filter.shared_resource_rule;
  }), /RelA filter: selected filter lacks its shared expression resource rule/);
  assert.match(run(undefined, routes => {
    const filter = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    requireFixtureValue(requireFixtureValue(filter.shared_resource_rule).selected_entrypoint.roles).pop();
  }), /RelA filter: selected_entrypoint shared resource rule lacks reachability or evidence/);
  assert.match(run(undefined, routes => {
    const filter = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    requireFixtureValue(filter.shared_resource_rule).selected_entrypoint.caller =
      'src/execution_relation/stable_order.mbt';
  }), /RelA filter: selected_entrypoint shared resource rule lacks reachability or evidence/);
});

test('assured path claims retain the completed selection routes', () => {
  assert.match(run(manifest => {
    manifest.assured_production_paths = manifest.assured_production_paths
      .filter(claim => claim.operation !== 'sort');
  }), /assured production claims differ from resource-assured routes/);
  assert.match(run(undefined, routes => {
    const take = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    delete requireFixtureValue(take.resource_assurance).selected_entrypoint;
  }), /RelA:take:selected_entrypoint: assured production claim lacks its exact route proofs/);
});

test('assured path claims reject duplicate or invented routes', () => {
  assert.match(run(manifest => {
    manifest.assured_production_paths.push(
      manifest.assured_production_paths[0]);
  }), /assured production claims differ from resource-assured routes/);
  assert.match(run(manifest => {
    manifest.assured_production_paths.push({
      family: 'SGA', operation: 'graph_diff', path: 'selected_entrypoint',
    });
  }), /SGA:graph_diff:selected_entrypoint: assured production claim lacks its exact route proofs/);
});

test('mixed-path gate rejects missing delivered prefix cancellation', () => {
  assert.match(run(undefined, value => {
    requireFixtureValue(value.mixed_paths[0].in_flight_cancel).fixture = 'missing-prefix-case';
  }), /mixed path graph_constructor_match_nodes_filter: missing delivered prefix cancellation fixture/);
});

test('mixed-path gate rejects missing selected Relation cancellation', () => {
  for (const carrier of ['Graph', 'Events', 'Vectors']) {
    assert.match(run(undefined, value => {
      requireFixtureValue(requireFixtureEntry(value.mixed_paths, path => path.carrier === carrier)
        .selected_in_flight_cancel).fixture = 'missing-selected-case';
    }), new RegExp(`mixed path .*: missing delivered selected Relation cancellation fixture`));
  }
});

test('mixed-path gate preserves Carrier, Bridge, and Relation roles', () => {
  assert.match(run(undefined, value => {
    value.mixed_paths[0].operations = ['subgraph', 'degree', 'filter'];
  }), /mixed path graph_constructor_match_nodes_filter: Carrier, formal Bridge, and Relation roles differ/);
});

test('resource completion requires each typed Carrier prefix', () => {
  for (const carrier of ['Graph', 'Events', 'Vectors']) {
    assert.match(run(undefined, value => {
      value.mixed_paths = value.mixed_paths.filter(path =>
        path.carrier !== carrier);
    }, ['--require-boundary-complete']),
    new RegExp(`${carrier}: typed prefix mixed-stage assurance is missing`));
  }
});

test('resource completion requires work and workspace proof independently', () => {
  assert.match(run(undefined, routes => {
    const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'match_nodes');
    delete requireFixtureValue(normalize.resource_assurance).entrypoint;
  }, ['--require-boundary-complete']),
    /SGA match_nodes: entrypoint work\/workspace assurance is missing/);
});

test('MATCH requires work and workspace evidence for both paths', () => {
  for (const path of ['entrypoint', 'selected_entrypoint']) {
    assert.match(run(undefined, routes => {
      const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === 'match_nodes');
      delete requireFixtureValue(requireFixtureValue(normalize.resource_assurance)[path].work).one_short_limit;
    }), new RegExp(`SGA match_nodes: ${path} operation work needs exact and one-short proofs`));
    assert.match(run(undefined, routes => {
      const normalize = requireFixtureEntry(routes.routes, entry => entry.family === 'SGA' &&
        entry.operation === 'match_nodes');
      delete requireFixtureValue(normalize.resource_assurance)[path].workspace;
    }), new RegExp(`SGA match_nodes: ${path} operation needs work and workspace assurance`));
  }
});









test('managed dispatch has no synchronous providerless lane', () => {
  const result = run(undefined, undefined, ['--require-boundary-complete']);
  assert.doesNotMatch(result,
    /providerless managed execution still computes synchronously/);
  assert.doesNotMatch(result, /providerless managed execution must be rejected/);
  assert.doesNotMatch(result, /managed execution lane inventory must be reviewed/);
  const driver = readFileSync(join(
    root, 'src/connectors/local/driver/managed_dispatch.mbt',
  ), 'utf8');
  assert.doesNotMatch(driver, /execute_local_managed_fixed_compute\(/);
});

test('ordinary and retained Store Local have no synchronous lane', () => {
  const result = run(undefined, undefined, ['--require-boundary-complete']);
  assert.doesNotMatch(result,
    /ordinary Local dispatch keeps a synchronous computation lane/);
  assert.doesNotMatch(result,
    /Node Local driver keeps a synchronous execute fallback/);
  assert.doesNotMatch(result,
    /retained Store Local lacks standard Host in-flight evidence/);
});

test('selected Relation provider has no synchronous row fallback', () => {
  const provider = readFileSync(join(
    root, 'src/connectors/local/selected_relation_provider.mbt',
  ), 'utf8');
  assert.match(provider, /fn selected_binding_rows_supported\(/);
  assert.doesNotMatch(provider, /@execution\.execute_selected_relation_step\(/);
});

test('strict gate recognizes cross join after positive pair work', () => {
  const result = run(undefined, undefined, ['--require-boundary-complete']);
  assert.doesNotMatch(result,
    /RelA cross_join: in-flight Host cancellation evidence is missing/);
  assert.doesNotMatch(result,
    /RelA cross_join: entrypoint boundary assurance is missing/);
});

test('strict cross join gate requires asynchronous cancellation during positive incomplete work', () => {
  const file = join(root, 'adapters/connectors/duckdb/node/test/standard-host.test.mjs');
  const original = fixtureSource(file).text;
  const begin = original.indexOf("name: 'external-cross-join-in-flight'");
  const end = original.indexOf('// Retained Store Local:', begin);
  assert(begin >= 0 && end > begin);
  const selected = original.slice(begin, end);
  for (const [before, after] of [
    ['setImmediate(() => crossJoinCancellation.abort())', 'crossJoinCancellation.abort()'],
    ['observation.work > 0n', 'observation.work >= 0n'],
    ['observation?.complete === false', 'observation?.complete === true'],
    ['crossJoinStopObservedAt >= crossJoinCancellationDeliveredAt', 'true'],
    ['crossJoinCancellationExecution.cleanupPending(), false', 'undefined, false'],
  ]) {
    assert(selected.includes(before), before);
    const text = original.slice(0, begin) + selected.replace(before, after) + original.slice(end);
    const sources = Object.freeze({...sourceTemplate,
      [file]: Object.freeze({...fixtureSource(file), text})});
    const result = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources, requireBoundaryComplete: true});
    assert(result.errors.includes('RelA cross_join: in-flight Host cancellation evidence is missing'), before);
  }
});

test('selected take needs both keyed and unkeyed resource branches', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    delete requireFixtureValue(requireFixtureValue(take.resource_assurance).selected_entrypoint.variants).keyed;
  }), /RelA take: selected_entrypoint needs unkeyed and keyed resource variants/);
});

test('selected sort needs ordered and empty resource branches', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    delete requireFixtureValue(requireFixtureValue(sort.resource_assurance).selected_entrypoint.variants).empty;
  }), /RelA sort: selected_entrypoint needs ordered and empty resource variants/);
});

test('selected sort loses proof when its ordered work fixture is removed', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    requireFixtureEntry(sort.boundary_tests, item =>
      item.role === 'sort_ordered_work_exact_one_short').fixture =
      'missing-ordered-work-case';
  }), /RelA sort: missing operation boundary fixture missing-ordered-work-case/);
});

test('selected sort rejects an empty-branch proof from ordered sort', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    requireFixtureValue(requireFixtureValue(requireFixtureValue(sort.resource_assurance).selected_entrypoint.variants).empty
      .workspace).one_short_limit = 'sort_ordered_workspace_one_short';
  }), /RelA sort: selected_entrypoint empty workspace lacks an executable fixture/);
});

test('selected take loses resource proof when a fixture is removed', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    requireFixtureEntry(take.boundary_tests, item =>
      item.role === 'take_unkeyed_workspace_exact_one_short').fixture =
      'missing-unkeyed-workspace-case';
  }), /RelA take: missing operation boundary fixture missing-unkeyed-workspace-case/);
});

test('selected take rejects a borrowed resource role', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    requireFixtureValue(requireFixtureValue(requireFixtureValue(take.resource_assurance).selected_entrypoint.variants).unkeyed
      .workspace).one_short_limit = 'take_keyed_workspace_exact_one_short';
  }), /RelA take: selected_entrypoint unkeyed workspace lacks an executable fixture/);
});

test('resource gate rejects a borrowed work fixture', () => {
  assert.match(run(undefined, value => {
    const bounds = requireFixtureEntry(value.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'match_nodes');
    bounds.resource_assurance = {
      entrypoint: {
        work: {
          exact_limit: 'product_work_workspace_exact_one_short',
          one_short_limit: 'product_work_workspace_exact_one_short',
        },
        workspace: {
          exact_limit: 'match_nodes_identity_workspace_exact_one_short',
          one_short_limit: 'match_nodes_identity_workspace_exact_one_short',
        },
      },
    };
  }), /SGA match_nodes: entrypoint operation work lacks an executable fixture/);
});

test('resource gate keeps assertion work proofs variant-specific', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.resource_assurance = {
      selected_entrypoint: {
        variants: {
          where: {
            work: {
              exact_limit: 'assert_where_input_exact',
              one_short_limit: 'assert_where_input_one_short',
            },
            workspace: {
              exact_limit: 'assert_where_input_exact',
              one_short_limit: 'assert_where_input_one_short',
            },
          },
        },
      },
    };
  }), /RelA assert_rows: selected_entrypoint needs both resource variants/);
});

test('resource completion rejects every unassured operation', () => {
  assert.match(run(undefined, value => {
    const route = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'analytic');
    delete requireFixtureValue(route.path_assurance).entrypoint;
  }, ['--require-boundary-complete']),
  /RelA analytic: entrypoint boundary assurance is missing/);
});


test('Delta combined workspace and delivered stop cannot lose their registered proof roles', () => {
  const delta = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route=>route.operation==='apply_graph_delta');
  for (const [collection,role,expected] of [
    ['boundary_tests','delta_combined_workspace_exact_one_short',
      'SGA apply_graph_delta: entrypoint operation workspace lacks an executable fixture'],
    ['environment_tests','timer_delivered_bounded_application_cancel_and_cleanup',
      'SGA apply_graph_delta: entrypoint in_flight_cancel lacks an executable fixture'],
  ] as const) {
    const result = evaluate(undefined, routes => {
      delta(routes)[collection] = requireFixtureValue(delta(routes)[collection]).filter(item=>item.role!==role);
    });
    assert(result.errors.includes(expected), result.errors.join('\n'));
  }
  const result = evaluate(undefined, routes => {
    delete requireFixtureValue(delta(routes).resource_assurance).entrypoint;
  }, ['--require-boundary-complete']);
  assert(result.errors.includes('SGA apply_graph_delta: entrypoint work/workspace assurance is missing'));
});

test('strict resource completion accepts distinct direct and retained Graph lifecycle evidence', () => {
  assert.deepEqual(evaluate(undefined, undefined,
    ['--require-boundary-complete']).errors, []);
});

test('current Graph diff requires exact limits and delivered Host cancellation evidence', () => {
  for (const role of ['graph_diff_work_workspace_exact_one_short',
    'graph_diff_host_delivered_cancel_cleanup']) {
    assert.match(run(undefined, routes => {
      const diff = requireFixtureEntry(routes.routes, route=>route.operation === 'graph_diff');
      const records = requireFixtureValue(role.includes('host') ? diff.environment_tests : diff.boundary_tests);
      requireFixtureEntry(records, record=>record.role === role).fixture = 'missing-current-diff-case';
    }), /SGA graph_diff: missing (?:operation boundary|environment) fixture missing-current-diff-case/);
  }
});

test('Subgraph assurance cannot borrow selected cancellation for the fused entrypoint', () => {
  const subgraph = (routes: RouteInventoryFixture) => requireFixtureEntry(routes.routes, route=>route.operation==='subgraph');
  const borrowed = evaluate(undefined, routes => {
    const route = subgraph(routes);
    requireFixtureValue(route.path_assurance).entrypoint.in_flight_cancel =
      requireFixtureValue(route.path_assurance).selected_entrypoint.in_flight_cancel;
  }, ['--require-boundary-complete']);
  assert(borrowed.errors.includes(
    'SGA subgraph: subgraph_selected_host_in_flight_cancel is reused across production paths'));
  const missingTimer = evaluate(undefined, routes => {
    const route = subgraph(routes);
    route.environment_tests = requireFixtureValue(route.environment_tests).filter(
      item=>item.role !== 'subgraph_fused_host_in_flight_cancel');
  }, ['--require-boundary-complete']);
  assert(missingTimer.errors.includes('SGA subgraph: entrypoint in_flight_cancel lacks an executable fixture'));
  for (const [field, expected] of [
    ['path_assurance','SGA subgraph: entrypoint boundary assurance is missing'],
    ['resource_assurance','SGA subgraph: entrypoint work/workspace assurance is missing'],
  ] as const) {
    const result = evaluate(undefined, routes => {
      delete requireFixtureValue(subgraph(routes)[field]).entrypoint;
    }, ['--require-boundary-complete']);
    assert(result.errors.includes(expected), result.errors.join('\n'));
  }
});

test('whole-sequence take owes both keyed and unkeyed resource branches', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    delete requireFixtureValue(requireFixtureValue(take.resource_assurance).entrypoint.variants).keyed;
  }), /RelA take: entrypoint needs unkeyed and keyed resource variants/);
});

test('whole-sequence filter proof reuse needs its shared entrypoint grant', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    for (const grant of requireFixtureValue(filter.shared_proof_reuse)) {
      grant.paths = requireFixtureValue(grant.paths).filter(path => path !== 'entrypoint');
    }
  }), /RelA filter: shared proof reuse lacks an exact common entrypoint/);
});

test('resource completion also rejects an unassured SGA route', () => {
  assert.match(run(undefined, value => {
    const route = requireFixtureEntry(value.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'match_nodes');
    delete requireFixtureValue(route.path_assurance).entrypoint;
  }, ['--require-boundary-complete']),
  /SGA match_nodes: entrypoint boundary assurance is missing/);
});

test('resource completion requires the selected sort proof set', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    delete requireFixtureValue(sort.path_assurance).selected_entrypoint;
  }, ['--require-boundary-complete']),
  /RelA sort: selected_entrypoint boundary assurance is missing/);
});

test('resource completion requires the selected take proof set', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    delete requireFixtureValue(take.path_assurance).selected_entrypoint;
  }, ['--require-boundary-complete']),
  /RelA take: selected_entrypoint boundary assurance is missing/);
});

test('resource completion rejects borrowed proof roles on another route', () => {
  assert.match(run(undefined, value => {
    const path = requireFixtureEntry(value.routes, entry => entry.family === 'SGA' &&
      entry.operation === 'match_nodes');
    path.path_assurance = {
      entrypoint: {
        exact_limit: 'select_input_exact',
        one_short_limit: 'select_input_one_short',
        in_flight_cancel: 'select_in_flight_host_timer',
        cleanup: 'select_cancel_cleanup',
      },
    };
  }, ['--require-boundary-complete']),
  /SGA match_nodes: entrypoint exact_limit lacks an executable fixture/);
});

test('resource completion requires every registered selection path', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    requireFixtureValue(selection.path_assurance).entrypoint =
      requireFixtureValue(selection.path_assurance).selected_entrypoint;
  }, ['--require-boundary-complete']),
  /RelA select: shared proof reuse lacks an exact common entrypoint/);
});

test('resource gate rejects reuse justified by a different entrypoint', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    requireFixtureValue(selection.path_assurance).entrypoint =
      requireFixtureValue(selection.path_assurance).selected_entrypoint;
    selection.shared_proof_reuse = [
      'select_input_exact',
      'select_input_one_short',
      'select_in_flight_host_timer',
      'select_cancel_cleanup',
    ].map(role => ({
      role,
      paths: ['entrypoint', 'selected_entrypoint'],
      reason: 'Both paths are claimed to share all resource behavior.',
    }));
  }), /RelA select: shared proof reuse lacks an exact common entrypoint/);
});

test('resource completion rejects incomplete path assurance', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    delete requireFixtureValue(selection.path_assurance).ordinary_entrypoint;
  }, ['--require-boundary-complete']),
  /RelA select: ordinary_entrypoint boundary assurance is missing/);
});

test('ordinary select requires its delivered Host cancellation fixture', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    selection.environment_tests = requireFixtureValue(selection.environment_tests).filter(item =>
      item.role !== 'ordinary_select_in_flight_host_timer');
  }), /RelA select: ordinary_entrypoint in_flight_cancel lacks an executable fixture/);
});

test('ordinary filter requires its delivered Host cancellation fixture', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    filter.environment_tests = requireFixtureValue(filter.environment_tests).filter(item =>
      item.role !== 'ordinary_filter_in_flight_host_timer');
  }), /RelA filter: ordinary_entrypoint in_flight_cancel lacks an executable fixture/);
});

test('ordinary sort and take require delivered Host cancellation', () => {
  for (const [operation, role] of [
    ['sort', 'ordinary_sort_in_flight_host_timer'],
    ['take', 'ordinary_take_in_flight_host_timer'],
  ]) {
    assert.match(run(undefined, value => {
      const route = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== role);
    }), new RegExp(
      `RelA ${operation}: ordinary_entrypoint in_flight_cancel lacks an executable fixture`,
    ));
  }
});

test('ordinary sort and take retain their exact resource variants', () => {
  for (const [operation, variant] of [
    ['sort', 'empty'], ['take', 'keyed'],
  ]) {
    assert.match(run(undefined, value => {
      const route = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      delete requireFixtureValue(requireFixtureValue(route.resource_assurance).ordinary_entrypoint.variants)[variant];
    }), new RegExp(`RelA ${operation}: ordinary_entrypoint needs`));
  }
});

test('resource gate rejects a false in-flight assurance', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    requireFixtureValue(filter.path_assurance).selected_entrypoint.in_flight_cancel =
      'filter_cancel_cleanup';
  }), /RelA filter: selected_entrypoint in_flight_cancel lacks an executable fixture/);
});

test('resource gate rejects selected assurance without its product route', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    delete filter.selected_entrypoint;
  }), /RelA filter: assurance names an unregistered production path/);
});

test('resource gate rejects an omitted operation', () => {
  assert.match(run(value => {
    requireFixtureValue(value.bindings[0].operations).pop();
  }), /authoritative inventories/);
});

test('resource gate rejects a profile without allocation evidence', () => {
  assert.match(run(value => {
    value.profiles.sga_graph.evidence =
      requireFixtureValue(value.profiles.sga_graph.evidence).filter(item =>
        !requireFixtureValue(item.facets).includes('admission_before_allocation'));
  }), /missing admission_before_allocation evidence/);
});

test('resource gate rejects an omitted execution phase', () => {
  assert.match(run(value => {
    delete requireFixtureValue(value.profiles.rela_rows.phase_inventory).value_construction;
  }), /missing specific value_construction phase accounting/);
});

test('resource gate rejects a missing fixture', () => {
  assert.match(run(value => {
    requireFixtureValue(value.profiles.tea_events.evidence)[0].fixture = 'missing fixture';
  }), /missing fixture/);
});

test('resource gate rejects an unknown implementation profile', () => {
  assert.match(run(value => {
    value.bindings[0].profile = 'unknown';
  }), /unknown profile/);
});

test('resource gate rejects an operation without a production route', () => {
  assert.match(run(undefined, value => {
    value.routes = value.routes.filter(entry =>
      entry.operation !== 'shortest_path');
  }), /production routes must exactly preserve/);
});

test('resource gate rejects a foreign production entrypoint', () => {
  assert.match(run(undefined, value => {
    requireFixtureValue(requireFixtureEntry(value.routes, entry => entry.operation === 'match_nodes')
      .entrypoint).symbol = 'missing_shortest_entrypoint';
  }), /SGA match_nodes: production entrypoint symbol is missing/);
});

test('resource gate rejects a bypassed provider call', () => {
  assert.match(run(undefined, value => {
    requireFixtureValue(requireFixtureEntry(value.routes, entry => entry.operation === 'match_nodes')
      .dispatch).marker = '@sga.start_shortest_bypass(';
  }), /SGA match_nodes: dispatch marker does not reach production source/);
});

test('resource gate refuses a test fixture as the production entrypoint', () => {
  assert.match(run(undefined, value => {
    requireFixtureValue(requireFixtureEntry(value.routes, entry => entry.operation === 'match_nodes')
      .entrypoint).path = 'src/query_integration/graph_construction_wbtest.mbt';
  }), /SGA match_nodes: entrypoint must bind a production source/);
});

test('resource gate rejects a reviewed operation without its exact boundary fixture', () => {
  assert.match(run(undefined, value => {
    requireFixtureValue(requireFixtureEntry(value.routes, entry => entry.operation === 'match_nodes')
      .boundary_tests)[0].fixture = 'missing exact boundary';
  }), /SGA match_nodes: missing operation boundary fixture/);
});








test('resource gate rejects an ordered take without its cancellation fixture', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    take.boundary_tests = requireFixtureValue(take.boundary_tests).filter(item =>
      item.role !== 'mixed_stage_sort_cancel_and_cleanup');
  }), /RelA take: reviewed mixed_stage_sort_cancel_and_cleanup fixture is missing/);
});

test('resource gate rejects take without ordinary quantum evidence', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    take.boundary_tests = requireFixtureValue(take.boundary_tests).filter(item =>
      item.role !== 'ordinary_take_quantum_and_lifetime');
  }), /RelA take: reviewed ordinary_take_quantum_and_lifetime fixture is missing/);
});

test('resource gate retains bounded values/select and values/take evidence', () => {
  for (const [operation, role, timer] of [
    ['select', 'values_split_select_lifetime',
      'values_split_select_in_flight_host_timer'],
    ['take', 'values_split_take_lifetime',
      'values_split_take_in_flight_host_timer'],
  ]) {
    assert.match(run(undefined, value => {
      const route = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA ${operation}: reviewed ${role} fixture is missing`));
    assert.match(run(undefined, value => {
      const route = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.environment_tests = requireFixtureValue(route.environment_tests).filter(item =>
        item.role !== timer);
    }), new RegExp(`RelA ${operation}: .*Host timer fixture is missing`));
  }
});

test('resource gate rejects take without its ordinary product route', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    delete take.ordinary_entrypoint;
  }), /RelA take: bounded selected and ordinary entrypoints are required/);
});

test('resource gate rejects a take without exact sort-work evidence', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    take.boundary_tests = requireFixtureValue(take.boundary_tests).filter(item =>
      item.role !== 'key_completion_work_exact_one_short');
  }), /RelA take: reviewed key_completion_work_exact_one_short fixture is missing/);
});

test('resource gate rejects a fixture connected to a foreign suite', () => {
  assert.match(run(undefined, value => {
    const take = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'take');
    requireFixtureEntry(take.boundary_tests, item =>
      item.role === 'key_completion_workspace_exact_one_short').suite =
      'moon:query_integration';
  }), /RelA take: boundary evidence must be suite-connected on all targets/);
});

test('resource gate rejects cross join without independent limits', () => {
  assert.match(run(undefined, value => {
    const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    join.boundary_tests = requireFixtureValue(join.boundary_tests).filter(item =>
      item.role !== 'product_work_workspace_exact_one_short');
  }), /RelA cross_join: reviewed product_work_workspace_exact_one_short fixture is missing/);
});

test('resource gate rejects cross join without delivered Host cancellation', () => {
  assert.match(run(undefined, value => {
    const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    requireFixtureEntry(join.environment_tests, item =>
      item.role === 'external_product_node_timer_cancel_cleanup').fixture =
      'missing-external-cross-join-timer';
  }), /RelA cross_join: missing environment fixture/);
});

test('strict cross join gate retains both in-flight product paths', () => {
  for (const role of [
    'external_product_node_timer_cancel_cleanup',
    'direct_product_node_timer_cancel_cleanup',
  ]) {
    assert.match(run(undefined, value => {
      const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'cross_join');
      join.environment_tests = requireFixtureValue(join.environment_tests).filter(item =>
        item.role !== role);
    }, ['--require-boundary-complete']),
    /RelA cross_join: in-flight Host cancellation evidence is missing/);
  }
});

test('resource gate retains both distinct timer paths', () => {
  for (const role of [
    'same_stage_distinct_timer_cancel_cleanup',
    'ordinary_distinct_in_flight_host_timer',
  ]) {
    assert.match(run(undefined, value => {
      const distinct = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'distinct');
      distinct.environment_tests = requireFixtureValue(distinct.environment_tests).filter(item =>
        item.role !== role);
    }), /RelA distinct: both distinct timer paths need executable evidence/);
  }
});

test('distinct resource assurance cannot lose its keyed variant', () => {
  assert.match(run(undefined, value => {
    const distinct = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'distinct');
    delete requireFixtureValue(requireFixtureValue(distinct.resource_assurance).ordinary_entrypoint.variants).keyed;
  }), /RelA distinct: ordinary_entrypoint needs unkeyed and keyed resource variants/);
});

test('resource gate requires the direct values-distinct split', () => {
  for (const role of [
    'same_stage_values_distinct_two_consumers',
    'same_stage_values_distinct_dag_selection',
    'same_stage_keyed_distinct_join',
  ]) {
    assert.match(run(undefined, value => {
      const distinct = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'distinct');
      distinct.boundary_tests = requireFixtureValue(distinct.boundary_tests).filter(item =>
        item.role !== role);
    }), new RegExp(`RelA distinct: selected ${role} fixture is missing`));
  }
});

test('resource gate requires mixed-stage cross join execution evidence', () => {
  assert.match(run(undefined, value => {
    const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    join.boundary_tests = requireFixtureValue(join.boundary_tests).filter(item =>
      item.role !== 'external_product_mixed_stage_two_consumers');
  }), /RelA cross_join: reviewed external_product_mixed_stage_two_consumers fixture is missing/);
  assert.match(run(undefined, value => {
    const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    join.environment_tests = requireFixtureValue(join.environment_tests).filter(item =>
      item.role !== 'external_product_mixed_stage_timer_cancel_cleanup');
  }), /RelA cross_join: mixed-stage timer cancellation fixture is missing/);
});

test('resource gate rejects an unbound external cross join work proof', () => {
  assert.match(run(undefined, value => {
    const join = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'cross_join');
    requireFixtureValue(requireFixtureValue(join.resource_assurance).external_input_entrypoint.work).exact_limit =
      'missing-external-work-proof';
  }), /RelA cross_join: external_input_entrypoint operation work lacks an executable fixture/);
});

test('resource gate rejects sort without mixed-stage evidence', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    sort.boundary_tests = requireFixtureValue(sort.boundary_tests).filter(item =>
      item.role !== 'mixed_stage_sort_quantum_and_lifetime');
  }), /RelA sort: reviewed mixed_stage_sort_quantum_and_lifetime fixture is missing/);
});

test('resource gate rejects sort without ordinary quantum evidence', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    sort.boundary_tests = requireFixtureValue(sort.boundary_tests).filter(item =>
      item.role !== 'ordinary_sort_quantum_and_lifetime');
  }), /RelA sort: reviewed ordinary_sort_quantum_and_lifetime fixture is missing/);
});

test('resource gate rejects sort without its real Host timer case', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    sort.environment_tests = [];
  }), /RelA sort: selected sort Host timer evidence is missing/);
});

test('resource gate rejects sort without its one-short workspace proof', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    sort.boundary_tests = requireFixtureValue(sort.boundary_tests).filter(item =>
      item.role !== 'selected_sort_workspace_one_short');
  }), /RelA sort: reviewed selected_sort_workspace_one_short fixture is missing/);
});

test('resource gate rejects sort without its selected product entrypoint', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    delete sort.selected_entrypoint;
  }), /RelA sort: bounded selected sort entrypoint is missing/);
});

test('resource gate rejects sort without its ordinary product entrypoint', () => {
  assert.match(run(undefined, value => {
    const sort = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'sort');
    delete sort.ordinary_entrypoint;
  }), /RelA sort: bounded ordinary sort entrypoint is missing/);
});

test('resource gate rejects assertion without failure cleanup', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_where_failure_cleanup');
  }), /RelA assert_rows: reviewed assert_where_failure_cleanup fixture is missing/);
});

test('resource gate rejects a missing unique assertion product route', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    delete assertion.additional_dispatch;
  }), /RelA assert_rows: selected and ordinary assertion forms must reach production/);
});

test('resource gate rejects unique assertion without its exact boundary', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_unique_exact_one_short_workspace');
  }), /RelA assert_rows: reviewed assert_unique_exact_one_short_workspace fixture is missing/);
});

test('resource gate rejects unique assertion without Host cancellation', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.environment_tests = [];
  }), /RelA assert_rows: assert_where_in_flight_host_timer fixture is missing/);
});

test('resource gate rejects mixed assertion-variant proof roles', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    requireFixtureValue(requireFixtureValue(assertion.path_assurance).selected_entrypoint.variants).where.in_flight_cancel =
      'assert_unique_in_flight_host_timer';
  }), /RelA assert_rows: selected_entrypoint where in_flight_cancel uses another variant's proof/);
});

test('resource gate rejects an omitted assertion variant', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    delete requireFixtureValue(requireFixtureValue(assertion.path_assurance).selected_entrypoint.variants).unique_by;
  }), /RelA assert_rows: selected_entrypoint assertion variants need separate proof sets/);
});

test('resource gate rejects flat assertion assurance', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    requireFixtureValue(assertion.path_assurance).selected_entrypoint =
      requireFixtureValue(requireFixtureValue(assertion.path_assurance).selected_entrypoint.variants).where;
  }), /RelA assert_rows: selected_entrypoint assertion variants need separate proof sets/);
});

test('resource gate rejects assertion without exact input admission', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_where_input_exact');
  }), /RelA assert_rows: reviewed assert_where_input_exact fixture is missing/);
});

test('resource gate rejects assertion without failed sort cleanup', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_unique_sort_failure_cleanup');
  }), /RelA assert_rows: reviewed assert_unique_sort_failure_cleanup fixture is missing/);
});

test('resource gate rejects selection without exact admission evidence', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    selection.boundary_tests = requireFixtureValue(selection.boundary_tests).filter(item =>
      item.role !== 'select_input_exact');
  }), /RelA select: reviewed select_input_exact fixture is missing/);
});

test('resource gate rejects filter without its one-short evidence', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    filter.boundary_tests = requireFixtureValue(filter.boundary_tests).filter(item =>
      item.role !== 'filter_input_one_short');
  }), /RelA filter: reviewed filter_input_one_short fixture is missing/);
});

test('resource gate rejects filter without ordinary quantum evidence', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    filter.boundary_tests = requireFixtureValue(filter.boundary_tests).filter(item =>
      item.role !== 'ordinary_filter_quantum_and_lifetime');
  }), /RelA filter: reviewed ordinary_filter_quantum_and_lifetime fixture is missing/);
});

test('resource gate rejects filter without its ordinary product route', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    delete filter.ordinary_entrypoint;
  }), /RelA filter: bounded ordinary entrypoint is missing/);
});

test('resource gate rejects filter without delivered Host cancellation', () => {
  assert.match(run(undefined, value => {
    const filter = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'filter');
    filter.environment_tests = [];
  }), /RelA filter: in-flight Host cancellation fixture is missing/);
});

test('resource gate rejects selection without its bounded product route', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    delete selection.selected_entrypoint;
  }), /RelA select: bounded selected entrypoint is missing/);
});

test('resource gate rejects selection without ordinary quantum evidence', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    selection.boundary_tests = requireFixtureValue(selection.boundary_tests).filter(item =>
      item.role !== 'ordinary_select_quantum_and_lifetime');
  }), /RelA select: reviewed ordinary_select_quantum_and_lifetime fixture is missing/);
});

test('resource gate rejects selection without ordinary product route', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    delete selection.ordinary_entrypoint;
  }), /RelA select: bounded ordinary entrypoint is missing/);
});

test('resource gate rejects selection without delivered Host cancellation', () => {
  assert.match(run(undefined, value => {
    const selection = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'select');
    selection.environment_tests = [];
  }), /RelA select: in-flight Host cancellation fixture is missing/);
});

test('resource gate rejects rename without its ordinary evidence', () => {
  assert.match(run(undefined, value => {
    const rename = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'rename');
    rename.boundary_tests = [];
  }), /RelA rename: reviewed ordinary_rename_quantum_and_lifetime fixture is missing/);
});

test('rename and drop lose bounded assurance when a resource proof is removed', () => {
  for (const operation of ['rename', 'drop']) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.boundary_tests = requireFixtureValue(route.boundary_tests).filter(item =>
        item.role !== `${operation}_work_exact_one_short`);
    }), new RegExp(`RelA ${operation}: ordinary_entrypoint operation work lacks an executable fixture`));
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route.environment_tests = [];
    }), new RegExp(`RelA ${operation}: ordinary_entrypoint in_flight_cancel lacks an executable fixture`));
  }
});

test('resource gate rejects drop without its bounded entrypoint', () => {
  assert.match(run(undefined, value => {
    const drop = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'drop');
    delete drop.ordinary_entrypoint;
  }), /RelA drop: bounded ordinary entrypoint is missing/);
});

test('resource gate rejects derive without its ordinary bounded route', () => {
  assert.match(run(undefined, value => {
    const derive = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    delete derive.ordinary_entrypoint;
  }), /RelA derive: bounded ordinary entrypoint is missing/);
  assert.match(run(undefined, value => {
    const derive = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    derive.boundary_tests = [];
  }), /RelA derive: reviewed ordinary_derive_quantum_and_lifetime fixture is missing/);
  assert.match(run(undefined, value => {
    const derive = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    derive.environment_tests = [];
  }), /RelA derive: ordinary derive Host timer evidence is missing/);
});

test('indexed row assurance requires name limits stop and public evidence', () => {
  for (const [kind, role] of [
    ['boundary_tests', 'derive_indexed_snapshot_limits'],
    ['boundary_tests', 'derive_row_name_limits'],
    ['boundary_tests', 'derive_row_name_stop'],
    ['environment_tests', 'derive_indexed_snapshot_public'],
  ] as const) {
    assert.match(run(undefined, routes => {
      const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === 'derive');
      derive[kind] = requireFixtureValue(derive[kind]).filter(entry => entry.role !== role);
    }), /(?:derive_(?:indexed_snapshot_limits|row_name_limits|row_name_stop)|indexed snapshot public) fixture is missing/u);
  }
});

test('row metadata assurance requires lookup phase stop projection and quantum evidence', () => {
  for (const role of ['derive_metadata_lookup', 'derive_metadata_prepare_stop',
    'derive_metadata_projection_stop', 'derive_metadata_quantum']) {
    assert.match(run(undefined, routes => {
      const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'derive');
      derive.boundary_tests = requireFixtureValue(derive.boundary_tests).filter(entry => entry.role !== role);
    }), new RegExp(`${role} fixture is missing`, 'u'));
  }
});

test('ordered metadata assurance requires limits stop quantum and public evidence', () => {
  for (const [operation, kind, role] of [
    ['sort', 'boundary_tests', 'ordered_metadata_term_limits'],
    ...['sort', 'take'].flatMap(operation => [
      [operation, 'boundary_tests', 'ordered_metadata_quantum'],
      [operation, 'boundary_tests', 'ordered_metadata_stop'],
      [operation, 'environment_tests', 'ordered_metadata_public'],
    ] as const),
  ] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
    }), /(?:ordered_metadata_(?:term_limits|quantum|stop)|ordered metadata public) fixture is missing/u);
  }
});

test('generated metadata assurance requires limits stop quantum and public evidence', () => {
  for (const [operation, kind, role] of [
    ['json_pick', 'boundary_tests', 'generated_metadata_workspace'],
    ['json_pick', 'boundary_tests', 'generated_metadata_work'],
    ...['json_pick', 'watermark_rows', 'lag'].flatMap(operation => [
      [operation, 'boundary_tests', 'generated_metadata_quantum'],
      [operation, 'boundary_tests', 'generated_metadata_stop'],
      [operation, 'environment_tests', 'generated_metadata_public'],
    ] as const),
  ] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === operation);
      route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
    }), /(?:generated_metadata_(?:workspace|work|quantum|stop)|generated metadata public) fixture is missing/u);
  }
});

test('borrowed JSON path assurance requires limits stop and public evidence', () => {
  for (const [kind, role] of [['boundary_tests', 'borrowed_json_path_work'],
    ['boundary_tests', 'borrowed_json_path_stop'],
    ['environment_tests', 'borrowed_json_path_public']] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'json_pick');
      route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
    }), /(?:borrowed_json_path_(?:work|stop)|borrowed JSON path public) fixture is missing/u);
  }
});

test('borrowed row bindings assurance requires values shadow stop and public evidence', () => {
  for (const [kind, role] of [['boundary_tests', 'derive_borrowed_bindings_values'],
    ['boundary_tests', 'derive_borrowed_bindings_shadow'],
    ['boundary_tests', 'derive_borrowed_bindings_stop'],
    ['environment_tests', 'derive_borrowed_bindings_public']] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'derive');
      route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
    }), /(?:derive_borrowed_bindings_(?:values|shadow|stop)|borrowed bindings public) fixture is missing/u);
  }
});

test('ordered bindings assurance requires its public Plan connection evidence', () => {
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    derive.environment_tests = requireFixtureValue(derive.environment_tests).filter(entry =>
      entry.role !== 'derive_ordered_bindings_public');
  }), /ordered bindings public fixture is missing/u);
});

test('compound output ports require operation-specific limit quantum stop and public evidence', () => {
  for (const [operation, kind] of [['join','join'], ['nest','nest'],
    ['interval_join','interval'], ['asof_join','asof'], ['sequence','sequence']]) {
    for (const part of ['limit','quantum','stop','public']) {
      const role = `${kind}_compound_output_port_${part}`;
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry => entry.operation === operation);
        const collection = part === 'public' ? 'environment_tests' : 'boundary_tests';
        route[collection] = requireFixtureValue(route[collection]).filter(entry => entry.role !== role);
      }), new RegExp(`${role} fixture is missing`, 'u'));
    }
  }
});

test('shared output reclamation requires installed custody and independent fixtures', () => {
  const baseline = validateResourceAccounting({root,manifest:manifestTemplate,
    routes:routesTemplate,sources:sourceTemplate});
  assert.deepEqual(baseline.errors.filter(error=>error.includes('shared output reclamation')),[]);
  for (const [relative,marker] of [
    ['src/execution_relation/bounded_values.mbt',
      'reclaim_bounded_admitted_output(output, state.accepted.val)'],
    ['src/connectors/local/values_provider.mbt',
      '@execution.bounded_values_cleanup_pending('],
    ['src/execution_relation/admitted_input.mbt',
      'row[row.length() - 1] = @admitted.null_value()'],
    ['src/execution_relation/admitted_input.mbt',
      'row.cells[row.cells.length() - 1] = None'],
    ['src/execution_relation/admitted_output.mbt', 'if accepted {'],
    ...[
      'bounded Values retains output reclamation custody across cleanup slices',
      'bounded output append failure keeps private rows until sliced cleanup',
      'sliced reclamation never mutates sealed output or presence source cells',
      'failed completion retains sealed unaccepted output for sliced cleanup',
      'cleanup change does not imply completion after an unaccepted kernel result',
    ].map(name=>['src/execution_relation/admitted_output_reclamation_wbtest.mbt',
      `test "${name}"`]),
  ]) {
    const file=join(root,relative),source=fixtureSource(file);
    assert.ok(source?.exists && source.text.includes(marker));
    const sources=Object.freeze({...sourceTemplate,
      [file]:Object.freeze({...source,text:source.text.replaceAll(marker,'missing_reclamation')})});
    const result=validateResourceAccounting({root,manifest:manifestTemplate,
      routes:routesTemplate,sources});
    assert.match(result.errors.join('\n'),/shared output reclamation/u);
  }
});

for (const kernel of ['cross_join', 'unnest']) {
  test(`shared counted ${kernel} reclamation requires original completion and buffer custody`, () => {
    const baseline = validateResourceAccounting({root, manifest: manifestTemplate,
      routes: routesTemplate, sources: sourceTemplate});
    const message = `${kernel}: shared output reclamation custody connection is missing`;
    assert.ok(!baseline.errors.includes(message));
    const execution = `src/execution_relation/bounded_${kernel}.mbt`;
    const mutations = [
      [execution, 'reclaim_bounded_admitted_output_counted(', 'missing_reclamation('],
      [execution, '      state.accepted.val,', '      false,'],
      [execution, 'if !released {', 'if removed == 0 {'],
      [execution, '    state.output = None', '    state.output = Some(output)'],
      ['src/execution_relation/admitted_output.mbt',
        'return (true, 0)', 'return (false, 0)'],
      ['src/execution_relation/admitted_output.mbt',
        'advance_admitted_buffer_reclamation_counted(output.buffer, 64)',
        'advance_admitted_buffer_reclamation_counted(other.buffer, 64)'],
      ['src/execution_relation/admitted_output.mbt',
        'advance_admitted_buffer_reclamation_counted(output.buffer, 64)',
        'advance_admitted_buffer_reclamation_counted(output.buffer, 128)'],
      [`src/connectors/local/${kernel}_provider.mbt`,
        `@execution.bounded_${kernel}_cleanup_pending(`, 'missing_cleanup_pending('],
    ];
    for (const [relative, marker, replacement] of mutations) {
      const file = join(root, relative), source = fixtureSource(file);
      assert.ok(source?.exists && source.text.includes(marker), marker);
      const sources = Object.freeze({...sourceTemplate,
        [file]: Object.freeze({...source, text: source.text.replace(marker, replacement)})});
      const result = validateResourceAccounting({root, manifest: manifestTemplate,
        routes: routesTemplate, sources});
      assert.ok(result.errors.includes(message), `${relative}: ${marker}`);
    }
  });
}

test('sequence position assurance requires boundary and retained public evidence', () => {
  for (const part of ['quantum','workspace','stop','cleanup','public']) {
    const role=`sequence_position_${part}`;
    assert.match(run(undefined,routes=>{
      const route=requireFixtureEntry(routes.routes, entry=>entry.operation==='sequence');
      const collection=part==='public'?'environment_tests':'boundary_tests';
      route[collection]=requireFixtureValue(route[collection]).filter(entry=>entry.role!==role);
    }),new RegExp(`${role} fixture is missing`,'u'));
  }
});

test('sequence position assurance rejects missing copy release and pending connections', () => {
  const baseline=validateResourceAccounting({root,manifest:manifestTemplate,
    routes:routesTemplate,sources:sourceTemplate});
  assert.deepEqual(baseline.errors.filter(error=>error.includes('sequence position')),[]);
  for (const [relative,markers] of [
    ['src/execution_relation/bounded_sequence_match.mbt',
      ['CopyPositions =>','ReleaseGroup =>','ReleaseMatches =>',
        'ReleasePredicateInput =>','state.copy_positions.push(source[state.copy_index])',
        'for _ in 0..<64']],
    ['src/local_tea_provider/sequence_match.mbt',
      ['@execution.bounded_sequence_match_cleanup_pending(']],
  ] as const) {
    const file=join(root,relative);
    for (const marker of markers) {
      const text=fixtureSource(file).text;
      assert.ok(text.includes(marker));
      const sources=Object.freeze({...sourceTemplate,
        [file]:Object.freeze({...fixtureSource(file),
          text:text.replaceAll(marker,'missing_position_connection(')})});
      const result=validateResourceAccounting({root,manifest:manifestTemplate,
        routes:routesTemplate,sources});
      assert.match(result.errors.join('\n'),
        /sequence position copying or cleanup connection is missing/u);
    }
  }
});

test('compound metadata requires operation-connected boundary and public evidence', () => {
  for (const [operation,kind] of [['join','join'], ['nest','nest'], ['interval_join','interval'],
    ['asof_join','asof'], ['group','count'], ['sequence','sequence']]) {
    for (const part of ['limit','workspace','quantum','stop','public']) {
      const role=`${kind}_compound_metadata_${part}`;
      assert.match(run(undefined,routes=>{
        const route=requireFixtureEntry(routes.routes, entry=>entry.operation===operation);
        const collection=part==='public'?'environment_tests':'boundary_tests';
        route[collection]=requireFixtureValue(route[collection]).filter(entry=>entry.role!==role);
      }),new RegExp(`${role} fixture is missing`,'u'));
    }
  }
});

test('compound metadata rejects missing production lookup charge and cleanup', () => {
  const baseline=validateResourceAccounting({root,manifest:manifestTemplate,
    routes:routesTemplate,sources:sourceTemplate});
  assert.deepEqual(baseline.errors.filter(error=>error.includes('compound metadata')),[]);
  const cases = ['join','nest','interval_join','asof_join'].map<[string, string[]]>(kernel => [
    `src/execution_relation/bounded_${kernel}.mbt`,
    ['start_charged_row_metadata_lookup(', 'advance_charged_row_metadata_lookup(',
      'close_row_metadata_lookup('],
  ]);
  cases.push(['src/execution_relation/row_metadata_cursor.mbt',
    ['advance_row_metadata_lookup(', 'text_function_scalar(', 'spend_control(']]);
  cases.push(['src/execution_relation/bounded_join.mbt',
    ['start_row_name_charge(', 'advance_row_name_charge(', 'close_row_name_charge(']]);
  cases.push(['src/execution_relation/bounded_global_count.mbt',
    ['start_row_metadata_lookup(', 'advance_row_metadata_lookup(',
      'close_row_metadata_lookup(', 'start_row_name_charge(',
      'advance_row_name_charge(', 'close_row_name_charge(']]);
  cases.push(['src/execution_relation/bounded_sequence_match.mbt',
    ['start_charged_row_metadata_lookup(', 'advance_charged_row_metadata_lookup(',
      'close_row_metadata_lookup(', 'start_row_name_charge(',
      'advance_row_name_charge(', 'close_row_name_charge(',
      'indexed_expression_input(', 'start_predicate_expression_with_input(',
      'bounded_sequence_pattern_name(', 'advance_bounded_text_charge(']]);
  for (const [relative,markers] of cases) {
    const file=join(root,relative);
    for (const marker of markers) {
      const text=fixtureSource(file).text;
      assert.ok(text.includes(marker));
      const sources=Object.freeze({...sourceTemplate,
        [file]:Object.freeze({...fixtureSource(file),
          text:text.replaceAll(marker,'missing_metadata_connection(')}),
      });
      const result=validateResourceAccounting({root,manifest:manifestTemplate,
        routes:routesTemplate,sources});
      assert.match(result.errors.join('\n'),
        /compound metadata production cursor connection is missing/u);
    }
  }
});

test('compound output ports reject missing production cursor and cleanup connections', () => {
  const baseline = validateResourceAccounting({root, manifest:manifestTemplate,
    routes:routesTemplate, sources:sourceTemplate});
  assert.deepEqual(baseline.errors.filter(error => error.includes('compound output port')), []);
  for (const kernel of ['join','nest','interval_join','asof_join','sequence_match']) {
    const file = join(root, `src/execution_relation/bounded_${kernel}.mbt`);
    for (const marker of ['start_trusted_output_preparation(',
      'advance_trusted_output_preparation(', 'finish_trusted_output_preparation(',
      'cancel_trusted_output_preparation(']) {
      const text = fixtureSource(file).text;
      assert.ok(text.includes(marker));
      const sources = Object.freeze({...sourceTemplate,
        [file]: Object.freeze({...fixtureSource(file),
          text:text.replaceAll(marker, 'missing_cursor_connection(')}),
      });
      const result = validateResourceAccounting({root, manifest:manifestTemplate,
        routes:routesTemplate, sources});
      assert.match(result.errors.join('\n'),
        /compound output port production cursor connection is missing/u);
    }
  }
});

test('unary output ports require operation-specific limit quantum stop and public evidence', () => {
  for (const [operation, kinds] of [['group', ['group','count']],
    ['analytic', ['analytic']], ['pivot', ['pivot']], ['row_window', ['window']],
    ['unpivot', ['unpivot']], ['unnest', ['unnest']]]) {
    for (const kind of kinds) {
      const parts = ['limit', 'quantum', 'stop'];
      if (!['analytic', 'pivot'].includes(kind)) parts.push('public');
      for (const part of parts) {
        const role = `${kind}_unary_output_port_${part}`;
        assert.match(run(undefined, routes => {
          const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
            entry.operation === operation);
          const collection = part === 'public' ? 'environment_tests' : 'boundary_tests';
          route[collection] = requireFixtureValue(route[collection]).filter(entry => entry.role !== role);
        }), new RegExp(`${role} fixture is missing`, 'u'));
      }
    }
  }
});

test('unary output ports reject missing production cursor and cleanup connections', () => {
  for (const kernel of ['group', 'global_count', 'row_window', 'unpivot', 'unnest']) {
    const file = join(root, `src/execution_relation/bounded_${kernel}.mbt`);
    for (const marker of ['start_trusted_output_preparation(',
      'advance_trusted_output_preparation(', 'finish_trusted_output_preparation(',
      'cancel_trusted_output_preparation(']) {
      const text = fixtureSource(file).text;
      assert.ok(text.includes(marker));
      const sources = Object.freeze({...sourceTemplate,
        [file]: Object.freeze({...fixtureSource(file),
          text:text.replaceAll(marker, 'missing_cursor_connection(')}),
      });
      const result = validateResourceAccounting({root, manifest:manifestTemplate,
        routes:routesTemplate, sources});
      assert.match(result.errors.join('\n'),
        /unary output port production cursor connection is missing/u);
    }
  }
});

test('Values and binary output ports require limit quantum stop and public evidence', () => {
  for (const operation of ['values', 'append', 'except', 'intersect', 'cross_join']) {
    for (const [kind, role] of [
      ['boundary_tests', 'completion_port_limit'],
      ['boundary_tests', 'completion_port_quantum'],
      ['boundary_tests', 'completion_port_stop'],
      ['environment_tests', 'completion_port_public'],
    ] as const) {
      assert.match(run(undefined, routes => {
        const route = requireFixtureEntry(routes.routes, entry =>
          entry.family === 'RelA' && entry.operation === operation);
        route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
      }), new RegExp(`RelA ${operation}: ${role} fixture is missing`, 'u'));
    }
  }
});

test('output port preparation assurance requires limit quantum and stop evidence', () => {
  for (const role of ['derive_output_port_limit', 'derive_output_port_quantum',
    'derive_output_port_stop']) {
    assert.match(run(undefined, routes => {
      const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'derive');
      derive.boundary_tests = requireFixtureValue(derive.boundary_tests).filter(entry => entry.role !== role);
    }), /derive_output_port_(?:limit|quantum|stop) fixture is missing/u);
  }
});

test('string aggregation assurance requires limits stop and public evidence', () => {
  for (const [kind,role] of [['boundary_tests','group_string_cursor_limits'],
    ['boundary_tests','group_string_cursor_stop'],['environment_tests','group_string_cursor_public']] as const) {
    assert.match(run(undefined, routes => {
      const group=requireFixtureEntry(routes.routes, entry=>entry.family==='RelA'&&entry.operation==='group');
      group[kind]=requireFixtureValue(group[kind]).filter(entry=>entry.role!==role);
    }), /(?:group_string_cursor_(?:limits|stop)|string cursor public) fixture is missing/u);
  }
});

test('raw Text conversion assurance requires common and public evidence', () => {
  for (const [operation,kind,role] of [
    ['derive','boundary_tests','derive_raw_text_child_limits'],
    ['derive','boundary_tests','derive_raw_text_child_stop'],
    ['derive','environment_tests','derive_raw_text_child_public'],
    ['group','boundary_tests','group_raw_text_array_limits_stop'],
    ['group','environment_tests','group_raw_text_array_public'],
  ] as const) {
    assert.match(run(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === operation);
      route[kind] = requireFixtureValue(route[kind]).filter(entry => entry.role !== role);
    }), /(?:raw Text.*|derive_raw_text_child_(?:limits|stop)) fixture is missing/u);
  }
});

test('derive loses bounded assurance when a resource proof is removed', () => {
  for (const role of ['derive_property_name_limits', 'derive_property_name_stop',
    'derive_field_name_limits', 'derive_field_name_stop',
    'derive_object_name_limits', 'derive_object_name_stop']) {
    assert.match(run(undefined, routes => {
      const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === 'derive');
      derive.boundary_tests = requireFixtureValue(derive.boundary_tests).filter(item => item.role !== role);
    }), new RegExp(`RelA derive: ${role} fixture is missing`, 'u'));
  }
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === 'derive');
    derive.environment_tests = requireFixtureValue(derive.environment_tests).filter(item => item.role !== 'derive_property_name_public');
  }), /RelA derive: property name public fixture is missing/u);
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === 'derive');
    derive.environment_tests = requireFixtureValue(derive.environment_tests).filter(item => item.role !== 'derive_field_name_public');
  }), /RelA derive: field name public fixture is missing/u);
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' && entry.operation === 'derive');
    derive.environment_tests = requireFixtureValue(derive.environment_tests).filter(item => item.role !== 'derive_object_name_public');
  }), /RelA derive: constructed object name public fixture is missing/u);
  for (const role of [
    'derive_scalar_work_exact_one_short',
    'derive_scalar_workspace_exact_one_short',
    'derive_input_exact_one_short',
    'derive_cancel_cleanup',
  ]) {
    assert.match(run(undefined, routes => {
      const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
        entry.operation === 'derive');
      derive.boundary_tests = requireFixtureValue(derive.boundary_tests).filter(item =>
        item.role !== role);
    }), /RelA derive: .*lacks an executable fixture/);
  }
  assert.match(run(undefined, routes => {
    const derive = requireFixtureEntry(routes.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'derive');
    derive.environment_tests = requireFixtureValue(derive.environment_tests).filter(item =>
      item.role !== 'same_stage_values_derive_timer_cancel_cleanup');
  }), /RelA derive: selected_entrypoint in_flight_cancel lacks an executable fixture/);
});

test('resource gate rejects assertions without ordinary bounded evidence', () => {
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    delete assertion.ordinary_entrypoint;
  }), /RelA assert_rows: selected and ordinary assertion forms must reach production/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'ordinary_assert_unique_quantum_and_lifetime');
  }), /RelA assert_rows: reviewed ordinary_assert_unique_quantum_and_lifetime fixture is missing/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.environment_tests = requireFixtureValue(assertion.environment_tests).filter(item =>
      item.role !== 'assert_where_ordinary_in_flight_host_timer');
  }), /RelA assert_rows: assert_where_ordinary_in_flight_host_timer fixture is missing/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_unique_work_workspace_exact_one_short');
  }), /RelA assert_rows: ordinary_entrypoint unique_by work lacks an executable fixture/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.boundary_tests = requireFixtureValue(assertion.boundary_tests).filter(item =>
      item.role !== 'assert_unique_values_split_lifetime');
  }), /RelA assert_rows: reviewed assert_unique_values_split_lifetime fixture is missing/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    assertion.environment_tests = requireFixtureValue(assertion.environment_tests).filter(item =>
      item.role !== 'assert_unique_values_split_host_timer');
  }), /RelA assert_rows: assert_unique_values_split_host_timer fixture is missing/);
  assert.match(run(undefined, value => {
    const assertion = requireFixtureEntry(value.routes, entry => entry.family === 'RelA' &&
      entry.operation === 'assert_rows');
    delete requireFixtureValue(requireFixtureValue(assertion.resource_assurance).ordinary_entrypoint.variants).where;
  }), /RelA assert_rows: ordinary_entrypoint needs both resource variants/);
});


test('resource validator inputs are immutable and errors are fresh in either order', () => {
  const options = {root, manifest: manifestTemplate, routes: routesTemplate,
    sources: sourceTemplate, requireBoundaryComplete: true};
  const before = JSON.stringify(options);
  const good = validateResourceAccounting(options);
  const callerErrors = good.errors;
  assert.deepEqual(good.errors, []);
  const badManifest = structuredClone(manifestTemplate);
  badManifest.bindings = [];
  const bad = validateResourceAccounting({...options, manifest: badManifest});
  assert.ok(bad.errors.length > 0);
  assert.deepEqual(validateResourceAccounting(options), good);
  assert.deepEqual(validateResourceAccounting({...options, manifest: badManifest}), bad);
  assert.notEqual(validateResourceAccounting(options).errors, good.errors);
  assert.equal(JSON.stringify(options), before);
  callerErrors.push('caller-owned error collection');
  assert.deepEqual(validateResourceAccounting(options).errors, []);
});

test('resource validator matches the CLI for scoped and strict independent rejections', () => {
  const omitMixed: RouteMutation = routes => { routes.mixed_paths = []; };
  assert.deepEqual(evaluate(undefined, omitMixed).errors, []);
  assert.match(run(undefined, omitMixed, ['--require-boundary-complete']),
    /typed prefix mixed-stage assurance is missing/u);
  const cases: Parameters<typeof evaluate>[] = [
    [undefined, undefined],
    [undefined, undefined, ['--require-boundary-complete']],
    [undefined, omitMixed, ['--require-boundary-complete']],
    [manifest => { manifest.bindings = []; }],
    [undefined, routes => { routes.routes[0].entrypoint = {path: 'missing.mbt'}; }],
    [undefined, undefined, ['--check-summary'], 'no summary markers'],
  ];
  for (const [mutator, routeMutator, args, gapsText] of cases) {
    assert.equal(run(mutator, routeMutator, args, gapsText),
      runCli(mutator, routeMutator, args, gapsText));
  }
});

test('resource source snapshots preserve missing files and cannot leak fixture edits', () => {
  assert.ok(Object.isFrozen(sourceTemplate));
  const {json} = fixtureSource(join(root, manifestTemplate.inventories.rela));
  const inventory = json as RelationInventory;
  assert.ok(Object.isFrozen(inventory.operations));
  assert.throws(() => { inventory.operations.length = 0; }, TypeError);
  const input = structuredClone(manifestTemplate);
  requireFixtureValue(input.profiles[Object.keys(input.profiles)[0]].sources).push('src/absent-resource-fixture.mbt');
  const changed = loadResourceAccountingSources({root, manifest: input,
    routes: routesTemplate, previousSources: sourceTemplate});
  assert.equal(changed[join(root, 'src/absent-resource-fixture.mbt')].exists, false);
  assert.equal(Object.hasOwn(sourceTemplate, join(root, 'src/absent-resource-fixture.mbt')), false);
  assert.match(validateResourceAccounting({root, manifest: input,
    routes: routesTemplate, sources: changed}).errors.join('\n'), /missing source/u);
  assert.deepEqual(evaluate().errors, []);
});


test('resource CLI honors environment, strict checks, and summary write custody', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-resource-cli-'));
  const target = join(directory, 'manifest.json');
  const gapsTarget = join(directory, 'gaps.md');
  const invoke = (args: string[] = [], extraEnv = {}) => execFileSync(process.execPath,
    [script, ...args], {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
      env: {...process.env, ACTQL_LOCAL_RESOURCE_AUDIT: target,
        ACTQL_LOCAL_RESOURCE_GAPS: gapsTarget, ...extraEnv}});
  try {
    writeFileSync(target, JSON.stringify(manifestTemplate));
    const stale = gapsTemplate.replace('| Registered operations | 68 |',
      '| Registered operations | 0 |');
    assert.notEqual(stale, gapsTemplate);
    writeFileSync(gapsTarget, stale);
    assert.throws(() => invoke(['--check-summary']), error =>
      exitedWithFailure(error) && /summary is stale/u.test(String(error.stderr)));
    const incompleteRoutes = structuredClone(routesTemplate);
    delete requireFixtureValue(requireFixtureEntry(incompleteRoutes.routes, route=>route.operation==='subgraph')
      .path_assurance).entrypoint;
    const incompletePath = join(directory, 'incomplete-routes.json');
    writeFileSync(incompletePath, JSON.stringify(incompleteRoutes));
    writeFileSync(target, JSON.stringify({...manifestTemplate,
      production_routes:incompletePath}));
    assert.throws(() => invoke(['--check-summary', '--write-summary',
      '--require-boundary-complete']), error => exitedWithFailure(error) &&
      String(error.stderr).includes('SGA subgraph: entrypoint boundary assurance is missing'));
    assert.equal(readFileSync(gapsTarget, 'utf8'), stale);
    writeFileSync(target, JSON.stringify(manifestTemplate));
    assert.match(invoke(['--check-summary', '--write-summary']), /68 operations/u);
    assert.equal(readFileSync(gapsTarget, 'utf8'), gapsTemplate);
    const rejected = structuredClone(manifestTemplate);
    rejected.bindings = [];
    writeFileSync(target, JSON.stringify(rejected));
    writeFileSync(gapsTarget, stale);
    assert.throws(() => invoke(['--check-summary', '--write-summary']), error =>
      exitedWithFailure(error) && /bindings must exactly preserve/u.test(String(error.stderr)));
    assert.equal(readFileSync(gapsTarget, 'utf8'), stale);
    assert.throws(() => invoke([], {ACTQL_LOCAL_RESOURCE_AUDIT:
      join(directory, 'missing.json')}), error => exitedWithFailure(error));
    writeFileSync(target, JSON.stringify(manifestTemplate));
    assert.throws(() => invoke(['--check-summary'], {ACTQL_LOCAL_RESOURCE_GAPS:
      join(directory, 'missing.md')}), error =>
      exitedWithFailure(error) && /ledger is missing/u.test(String(error.stderr)));
    assert.match(invoke([], {ACTQL_LOCAL_RESOURCE_AUDIT: '',
      ACTQL_LOCAL_RESOURCE_GAPS: ''}), /68 operations/u);
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
  assert.equal(existsSync(directory), false);
});

test('resource snapshots are explicit per-run source bytes rather than validation caches', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-resource-snapshot-'));
  const file = join(directory, 'source.mbt');
  try {
    const manifest = structuredClone(manifestTemplate);
    requireFixtureValue(manifest.profiles[Object.keys(manifest.profiles)[0]].sources).push(file);
    writeFileSync(file, 'first source');
    const first = loadResourceAccountingSources({root, manifest,
      routes: routesTemplate, previousSources: sourceTemplate});
    writeFileSync(file, 'second source');
    const reused = loadResourceAccountingSources({root, manifest,
      routes: routesTemplate, previousSources: first});
    const fresh = loadResourceAccountingSources({root, manifest, routes: routesTemplate});
    assert.equal(first[file].text, 'first source');
    assert.equal(reused[file].text, 'first source');
    assert.equal(fresh[file].text, 'second source');
    assert.equal(Object.hasOwn(sourceTemplate, file), false);
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
  assert.equal(existsSync(directory), false);
});


test('union cannot claim its logical workspace assurance without the independent boundary', () => {
  assert.match(run(undefined, routes => {
    const union = requireFixtureEntry(routes.routes, route => route.operation === 'union_graphs');
    union.boundary_tests = requireFixtureValue(union.boundary_tests).filter(item =>
      item.role !== 'union_workspace_exact_one_short_before_fold');
  }), /SGA union_graphs: entrypoint operation workspace lacks an executable fixture/);
});

test('subtraction cannot claim workspace assurance without its own boundary', () => {
  assert.match(run(undefined, routes => {
    const subtract = requireFixtureEntry(routes.routes, route => route.operation === 'subtract_graphs');
    subtract.boundary_tests = requireFixtureValue(subtract.boundary_tests).filter(item =>
      item.role !== 'subtract_workspace_exact_one_short_before_fold');
  }), /SGA subtract_graphs: entrypoint operation workspace lacks an executable fixture/);
});

test('synthetic typed refusals retain successful CLI summary-write and cleanup coverage', () => {
  // This isolated snapshot declares four typed pre-execution refusals, not
  // completion evidence for the current executable Graph implementations.
  const fixture = graphRefusalCounterfixture();
  const directory = mkdtempSync(join(tmpdir(), 'actql-resource-refusal-cli-'));
  try {
    // Reuse the tooling dependencies of the actual validator in this snapshot.
    mkdirSync(join(directory, 'node_modules'), {recursive: true});
    for (const dependency of ['acorn', 'typescript']) {
      symlinkSync(join(root, 'node_modules', dependency), join(directory, 'node_modules', dependency), 'dir');
    }
    for (const [file, record] of Object.entries(fixture.sources)) {
      const local = relative(root, file);
      assert.equal(local.startsWith('../'), false);
      if (!record.exists || record.directory) continue;
      const target = join(directory, local);
      mkdirSync(dirname(target), {recursive: true});
      writeFileSync(target, record.text);
    }
    // Copy the actual local import closure. Adding a shared validator helper
    // must not silently leave this isolated executable on an older source set.
    for (const local of localModuleGraphInputs(root, ['scripts/check-local-resource-accounting.mjs'])) {
      assert(!local.startsWith('/') && !local.split(/[\\/]/u).includes('..'));
      const target = join(directory, local);
      mkdirSync(dirname(target), {recursive: true});
      const snapshot = fixture.sources[join(root, local)];
      writeFileSync(target, snapshot?.text ?? readFileSync(join(root, local)));
    }
    const manifest = join(directory, relative(root, source));
    const routes = join(directory, manifestTemplate.production_routes);
    const refusalManifest = structuredClone(fixture.manifest);
    refusalManifest.assured_production_paths = refusalManifest.assured_production_paths
      .filter(claim => !currentPartialGraphOperations.includes(claim.operation));
    const inventoryFile = join(directory, refusalManifest.inventories.families);
    const inventory: FixtureFamilyInventory = JSON.parse(readFileSync(inventoryFile, 'utf8'));
    for (const operation of currentPartialGraphOperations) {
      const entry = requireFixtureEntry(inventory.operations, item => item.operation === operation);
      // A typed refusal is never resource/cancellation completion.
      entry.completed_layers = requireFixtureValue(entry.completed_layers).filter(layer =>
        !['resources', 'cancellation'].includes(layer));
    }
    writeFileSync(inventoryFile, JSON.stringify(inventory));
    writeFileSync(manifest, JSON.stringify(refusalManifest));
    writeFileSync(routes, JSON.stringify(fixture.routes));
    const gaps = join(directory, 'docs/reviews/2026-09-19-sga-veca-tea-local-gaps.md');
    writeFileSync(gaps, gapsTemplate);
    const invoke = (args: string[]) => execFileSync(process.execPath,
      [join(directory, 'scripts/check-local-resource-accounting.mjs'), ...args], {
        cwd: directory, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
        env: {...process.env, ACTQL_LOCAL_RESOURCE_AUDIT: manifest,
          ACTQL_LOCAL_RESOURCE_GAPS: gaps},
      });
    assert.throws(() => invoke(['--check-summary']), error => exitedWithFailure(error) &&
      /resource gaps ledger summary is stale/u.test(String(error.stderr)));
    assert.equal(readFileSync(gaps, 'utf8'), gapsTemplate);
    assert.match(invoke(['--check-summary', '--write-summary']),
      /4 typed pre-execution refusals \(not execution success\)/u);
    const written = readFileSync(gaps, 'utf8');
    assert.notEqual(written, gapsTemplate);
    assert.match(invoke(['--check-summary']), /4 typed pre-execution refusals/u);
    assert.equal(readFileSync(gaps, 'utf8'), written);
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
  assert.equal(existsSync(directory), false);
});

test('direct traversal Host evidence cannot borrow constructor work or selected cancellation', () => {
  const hostPath = join(root, 'adapters/connectors/duckdb/node/test/standard-host.test.mjs');
  const preparerPath = join(root, 'src/connectors/duckdb/conformance/subgraph_cancel_fixture.mbt');
  const host = fixtureSource(hostPath).text;
  const preparer = fixtureSource(preparerPath).text;
  for (const operation of ['reach', 'shortest_path']) {
    assert.equal(registeredDirectTraversalHostCase(operation, host, preparer), true);
    for (const [before, after] of [
      [/totalWork\s*\+=\s*work/gu, 'totalWork = work'],
      [/totalWork\s*>\s*constructorWork/gu, 'totalWork >= constructorWork'],
      [/abort\.abort\(\)/gu, 'void abort'],
      [/assert\.equal\(fixture\.subgraphCancelStopped\(fused\),\s*false,\s*'request is not stop acknowledgement'\)/gu,
        'void fused'],
      [/localStrategyContribution\(runtime,\s*undefined,\s*checked\)\.run\(/gu, 'unrelated('],
      [/assert\.equal\(advances,\s*settledAdvances,\s*'cleanup never resumes execution'\)/gu, 'void advances'],
    ] as const) {
      assert.ok(host.match(before), String(before));
      const changed = host.replaceAll(before, after);
      assert.equal(registeredDirectTraversalHostCase(operation, changed, preparer), false, String(before));
      const sources = Object.freeze({...sourceTemplate,
        [hostPath]: Object.freeze({...fixtureSource(hostPath), text: changed})});
      assert.ok(validateResourceAccounting({root, manifest: manifestTemplate,
        routes: routesTemplate, sources}).errors.includes(
        `SGA ${operation}: direct Host-driver traversal cancellation evidence is missing or detached`));
    }
    for (const marker of ['assert_eq(@execution.generated_sequence_step_count(generated), 2)',
      '@execution.constrain_generated_traversal(generated, 1, 8L * 8L, 8L)',
      '@execution.bind_completed_input(consumer, 0, owner, output)',
      '@local_sga_provider.provider(']) {
      assert.ok(preparer.includes(marker), marker);
      assert.equal(registeredDirectTraversalHostCase(operation, host,
        preparer.replace(marker, 'detached_fixture(')), false, marker);
    }
    for (const [before, after] of [
      [/schema:\s*\{\s*node_key:\s*\{\s*type:\s*'number',\s*nullable:\s*false\s*\}\s*\}/u,
        "schema:{node_key:{type:'number',nullable:false},extra:{type:'number',nullable:false}}"],
      [/rows:\s*Array\.from\(\{\s*length:\s*8\s*\}/u, 'rows:Array.from({length:9}'],
      [/nodes:\s*\[\s*\{\s*\.\.\.definition,\s*from:\s*'rows'\s*\}\s*\],\s*edges:\s*\[\s*\]/u,
        "nodes:[{...definition,from:'rows'}],edges:[{}]"],
      [/\{\s*graph:\s*\{\s*\.\.\.constructor,\s*nodes:\s*\[\s*\{\s*\.\.\.definition,\s*from:\s*'prior'\s*\}\s*\]\s*\},\s*as:\s*'g'\s*\},\s*consumer\s*\]/u,
        "{graph:{...constructor,nodes:[{...definition,from:'prior'}]},as:'g'},extraTransform,consumer]"],
    ] as const) {
      assert.ok(host.match(before), String(before));
      assert.equal(registeredDirectTraversalHostCase(operation,
        host.replace(before, after), preparer), false, String(before));
    }
    for (const marker of ['totalWork += work', 'abort.abort()']) {
      const detached = host.replaceAll(marker, 'void 0');
      for (const suffix of [`\nfunction unrelated() { ${marker}; }`, `\n/* ${marker} */`]) {
        assert.equal(registeredDirectTraversalHostCase(operation, detached + suffix, preparer), false);
      }
    }
    const ownerMarker = '@execution.bind_completed_input(consumer, 0, owner, output)';
    const detachedOwner = preparer.replace(ownerMarker, 'detached_input()');
    for (const suffix of [`\nfn unrelated() { ${ownerMarker} }`, `\n/* ${ownerMarker} */`]) {
      assert.equal(registeredDirectTraversalHostCase(operation, host, detachedOwner + suffix), false);
    }
    const result = evaluate(undefined, routes => {
      const route = requireFixtureEntry(routes.routes, entry => entry.operation === operation);
      requireFixtureValue(route.path_assurance).entrypoint.in_flight_cancel =
        requireFixtureValue(route.path_assurance).selected_entrypoint.in_flight_cancel;
    });
    assert.ok(result.errors.includes(
      `SGA ${operation}: direct Host-driver traversal cancellation evidence is missing or detached`));
  }
});
