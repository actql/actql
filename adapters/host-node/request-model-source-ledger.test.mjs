// Execute the actual pre-acquisition dispatch branch with explicit native
// Resource/Source ports; no nominal grant or physical Source is issued here.
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';
import {clientCreateNodeInferCleanup, clientCloseNodeInferCleanup, clientNodeInferCleanupPending}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {openNominalInstalledMockSource} from './fixtures/nominal-installed-mock-source.fixture.mjs';
import {checkNodeEntryCleanupBoundary} from './fixtures/node-entry-cleanup.fixture.mjs';

async function mockLedgerFixture({retireDuringBorrow = false} = {}) {
  const prepared = {}, request = {}, native = {}, original = {}, scope = {}, ledger = {}, calls = [];
  let model;
  const control = {
    checkClientCompiledRunOwner(c, p) {
      assert.strictEqual(c, plan.compiled);
      assert.strictEqual(p, prepared);
    },
    finishCheckedClientInferOriginalReadScope(compiled, definition, graph, actual, stopped) {
      assert.strictEqual(compiled, plan.compiled);
      assert.strictEqual(definition, plan.runDefinition);
      assert.strictEqual(graph, plan.inferGraph);
      assert.strictEqual(actual, scope);
      assert.equal(stopped, true);
      return true;
    },
  };
  const plan = {compiled: {}, runDefinition: {}, inferGraph: {}};
  const selected = {localMock: true, graph: plan.inferGraph, occurrence: {}};
  const capacities = [{managedRun: native, capacity: {}, transferBytes: 31n, executionBytes: 41n},
    {managedRun: native, capacity: {}, transferBytes: 51n, executionBytes: 61n}];
  const registry = {}, values = {}, fragment = {}, ordered = {}, setup = {}, sources = [{}, {}];
  const moon = {
    clientProgramAcquisitionCount: () => 2,
    clientProgramInstalledManagedRunCheck(actual, p, r) {
      assert.strictEqual(actual, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      return {$tag: 1};
    },
    clientProgramOpenInstalledManagedCaptureHost(parent, p, r, actualSources) {
      assert.strictEqual(parent, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      actualSources.forEach((value, index) => assert.strictEqual(value, sources[index]));
      assert.equal(actualSources.length, sources.length);
      calls.push('same Plan Host');
      return {$tag: 1, _0: setup};
    },
    clientProgramInstalledManagedRunPrepareLedger(parent, p, r, actual, transfers, executions, registryValue, value, f, o) {
      calls.push('original Ledger');
      assert.strictEqual(parent, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      assert.equal(actual.length, capacities.length);
      actual.forEach((capacity, index) => assert.strictEqual(capacity, capacities[index].capacity));
      assert.deepEqual(transfers, [31n, 51n]);
      assert.deepEqual(executions, [41n, 61n]);
      [registry, values, fragment, ordered].forEach((original, index) =>
        assert.strictEqual([registryValue, value, f, o][index], original));
      if (retireDuringBorrow) model.closed = true;
      return {$tag: 1, _0: ledger};
    },
  };
  const source = await openNominalInstalledMockSource({
    moon,
    assertCurrent() {},
    prepareManagedModelRun(p, r, selectedModel) {
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      calls.push('adopt Model');
      model = selectedModel;
      model.scope = scope;
      model.budget = {};
      model.component = {bindOriginal() {}};
      return {model, original, value: native, runtime: moon, prepared, request};
    },
  });
  const {profile} = source;
  const view = () => profile.modelPreparation(prepared, plan);
  return {prepared, request, native, plan, selected, control, capacities, ledger, calls, setup,
    captures: sources.map(value => ({capture: {source: () => value}})),
    view, model: () => model,
    adopt: () => profile.prepareManagedMockModelRun(prepared, request, control, plan, selected, () => {}),
    borrow: (sourceCapacities = capacities) => view().prepareAcquiredLedger(sourceCapacities, registry, values, fragment, ordered),
    async close() {
      if (model?.taken && !model.closed) assert.equal(await view().retire(), true);
      await source.close();
    }};
}

test('Mock Model dispatch uses the same adopted parent and one original two-Source Ledger', async () => {
  const f = await mockLedgerFixture();
  try {
    assert.strictEqual(f.adopt(), f.native);
    assert.strictEqual(f.adopt(), f.native);
    assert.strictEqual(f.borrow(), f.ledger);
    assert.strictEqual(f.model().sourceLedger, f.ledger);
    assert.throws(() => f.borrow(), /InstalledModelSourceLedgerAlreadyBorrowed/);
    assert.deepEqual(f.calls, ['adopt Model', 'original Ledger']);
  } finally {await f.close();}
});

test('Mock captured Model opens only its retained Plan after the original Scope is retained', async () => {
  const f = await mockLedgerFixture();
  try {
    f.adopt();
    const view = f.view();
    assert.throws(() => view.openCapturedHost(f.captures), /InstalledComposedInferHostUnavailable/);
    view.retain();
    assert.throws(() => view.openCapturedHost(f.captures.slice(0, 1)), /InstalledComposedInferHostUnavailable/);
    assert.strictEqual(view.openCapturedHost(f.captures), f.setup);
    assert.throws(() => view.openCapturedHost(f.captures), /InstalledComposedInferHostUnavailable/);
    assert.deepEqual(f.calls, ['adopt Model', 'same Plan Host']);
  } finally {await f.close();}
});

test('Mock Model Ledger refuses a foreign Source and retains post-callback retirement without reborrowing', async () => {
  const foreign = await mockLedgerFixture();
  try {
    foreign.adopt();
    assert.throws(() => foreign.borrow([{...foreign.capacities[0], managedRun: {}}, foreign.capacities[1]]),
      /InvalidInstalledMockModelPreparation/);
    assert.deepEqual(foreign.calls, ['adopt Model']);
  } finally {await foreign.close();}
  const f = await mockLedgerFixture({retireDuringBorrow: true});
  try {
    f.adopt();
    assert.throws(() => f.borrow(), /ForeignInstalledModelPreparation/);
    assert.strictEqual(f.model().sourceLedger, undefined);
    assert.equal(f.calls.filter(v => v === 'original Ledger').length, 1);
    assert.throws(() => f.borrow(), /InvalidInstalledMockModelPreparation/);
    assert.equal(f.calls.filter(v => v === 'original Ledger').length, 1);
  } finally {await f.close();}
});

const source = readFileSync(new URL('./client-dispatch-owner.mjs', import.meta.url), 'utf8');
const ast = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
let branch, selection;
const walk = (node, parents = []) => {
  if (!node || typeof node !== 'object') return;
  if (node.type === 'CallExpression' && node.callee?.object?.name === 'runInfer' &&
      node.callee.property?.name === 'prepareAcquiredLedger') {
    branch ??= parents.find(p => p.type === 'IfStatement' &&
      source.slice(p.test.start, p.test.end).includes('generatingContent || requestModelAcquired'));
  }
  if (node.type === 'VariableDeclaration' && node.declarations[0]?.id?.name === 'requestModelAcquired') selection = node;
  for (const value of Object.values(node)) {
    if (Array.isArray(value)) value.forEach(child => walk(child, [node, ...parents]));
    else if (value && typeof value === 'object') walk(value, [node, ...parents]);
  }
};
walk(ast); assert(branch);
const body = (selection ? source.slice(selection.start, selection.end) : '') + '\n' + source.slice(branch.start, branch.end);

test('plain Request Model dispatch borrows its same adopted Source Ledger before physical acquisition', async () => {
  const nativeParent = {}, prepared = {}, plan = {}, request = {}, access = {}, preparedSource = {},
    capacity = Object.freeze({managedRun: nativeParent}), ledger = {}, entry = {};
  const held = {managedRun: nativeParent, plan, preparedSource, preparedSourceAccess: access};
  const calls = [], installedSource = {sourceAccess: access, ledgerCapacity(actual) {
    assert.strictEqual(actual, preparedSource); calls.push('capacity'); return capacity;
  }};
  const ports = {held, entry, preparedProgram: prepared, requested: request, inferring: true,
    generatingContent: false, ordinaryContent: false, acquiring: true, multiple: false, keyedSelection: undefined,
    installedSource, checkpoints: undefined, submission: {requestId: 'fixture-request'},
    preparationLease: {}, moon: {},
    prepareAcquisition() {assert.fail('do not reconstruct the retained original Source');},
    retainDispatchPreparationHost(actualEntry, _moon, actualParent, actualPrepared, actualRequest, custody) {
      assert.strictEqual(actualEntry, entry); assert.strictEqual(actualParent, nativeParent);
      assert.strictEqual(actualPrepared, prepared); assert.strictEqual(actualRequest, request);
      assert.equal(custody, true); calls.push('same parent borrow');
    },
    prepareModelContentLedger() {assert.fail('plain Model has no Content prefix');},
    runInfer: {prepareAcquiredLedger(actual) {
      assert.deepEqual(actual, {preparedProgram: prepared, plan, sourceCapacity: capacity});
      calls.push('same Model Ledger'); return ledger;
    }}};
  const run = Function(...Object.keys(ports), `return (async () => {let ledger;${body};return ledger;})();`);
  assert.strictEqual(await run(...Object.values(ports)), ledger);
  assert.deepEqual(calls, ['same parent borrow', 'capacity', 'same Model Ledger']);
  assert.strictEqual(entry.acquisitionLedger, ledger);
  assert.equal(entry.borrowedSources, true);
});


test('same Model cleanup keeps the first nullable physical failure while retaining both original children', async () => {
  for (const primary of [undefined, null]) {
    const events = [], secondary = new Error('later continuation failure');
    const absent = () => undefined;
    const capture = {async close() {events.push('capture'); throw primary;}};
    const continuation = {async close() {events.push('continuation'); throw secondary;}};
    const ports = {evidence: absent, execution: absent, operation: absent, source: absent,
      publication_pending: () => false, capture: () => capture, continuation: () => continuation,
      original_closed: () => false,
      release_model_input() {assert.fail('failed child remains retained');}};
    const owner = clientCreateNodeInferCleanup();
    const flight = clientCloseNodeInferCleanup(owner, ports);
    assert.strictEqual(clientCloseNodeInferCleanup(owner, ports), flight);
    let caught = false;
    try {await flight;} catch (actual) {caught = true; assert.strictEqual(actual, primary);}
    assert.equal(caught, true); assert.deepEqual(events, ['capture', 'continuation']);
    assert.equal(clientNodeInferCleanupPending(owner, ports), true);
  }
});

test('fixed Node entry forwards only the original installed cleanup envelope beside its captured runtime composition', async () => {
  await checkNodeEntryCleanupBoundary({publicResult: true});
});

test('actual complete Model dispatcher retains its original Run before borrowing both Source slots and never selects a legacy Ledger', () => {
  let selected;
  const visit = node => {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'IfStatement' && source.slice(node.test.start, node.test.end).startsWith('capacities.some(value => value.managedRun !== undefined)')) {
      assert(!selected); selected = node;
    }
    for (const child of Object.values(node)) {if (Array.isArray(child)) child.forEach(visit); else if (child && typeof child === 'object') visit(child);}
  };
  visit(ast); assert(selected);
  const managed = {}, prepared = {}, request = {}, plan = {}, ledger = {}, entry = {},
    capacities = [{managedRun: managed, capacity: {}}, {managedRun: managed, capacity: {}}], calls = [], held = {managedRun: managed, plan};
  const ports = {capacities, managedRun: managed, held, preparedProgram: prepared, requested: request,
    registry: {}, values: {}, fragment: {}, ordered: {}, entry, preparationLease: {}, inferring: true, ordinaryContent: false,
    moon: {clientProgramInstalledManagedRunPrepareLedger() {assert.fail('Use the original Model getter with its sticky custody');},
      clientProgramPrepareMultiCapturedLocalInstalledLedger() {assert.fail('No legacy Model Ledger');}},
    checked: value => value,
    retainDispatchPreparationHost(e, _moon, value, p, r, owned) {
      assert.equal(e, entry); assert.equal(value, managed); assert.equal(p, prepared); assert.equal(r, request);
      assert.equal(owned, true); calls.push('same parent borrow');
    }, runInfer: {prepareAcquiredLedger(args) {
      assert.deepEqual(args, {preparedProgram: prepared, plan, sourceCapacities: capacities});
      calls.push('both original Source slots'); return ledger;
    }}};
  const run = Function(...Object.keys(ports), 'let ledger;'+source.slice(selected.start, selected.end)+';return ledger;');
  assert.equal(run(...Object.values(ports)), ledger); assert.equal(entry.borrowedSources, true);
  assert.deepEqual(calls, ['same parent borrow', 'both original Source slots']);
  capacities[1].managedRun = {};
  assert.throws(() => run(...Object.values(ports)), /InstalledMultiSourceOriginalRunUnavailable/);
  assert.deepEqual(calls, ['same parent borrow', 'both original Source slots']);
});
