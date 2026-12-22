import assert from 'node:assert/strict';
import test from 'node:test';
import {loadAcquiredEffectModelGroup} from './fixtures/acquired-effect-model-group.fixture.mjs';
import './acquired-effect-unknown-primary.test.mjs';
import './effect-preflight-custody.test.mjs';
import './acquired-model-publication.test.mjs';
import './acquired-direct-publication.test.mjs';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';
import {acquisitionEndHandoff, acquisitionFailure} from
  '../host-common/acquisition-outcome.mjs';
import {selectRestoredKeyedSource} from './acquired-effect-model-group.mjs';

test('acquisition end handoff rejects an unissued or conflicting statement',
  () => {
    const handoff = acquisitionEndHandoff();
    assert.throws(() => handoff.retain(new Error('Unissued')),
      {message: 'InvalidAcquisitionEndHandoff'});
    assert.equal(handoff.outcome(new Error('Wrapped')).outcome, 'unknown');
    const first = acquisitionFailure(new Error('ReadLost'), 'stopped');
    assert.equal(handoff.retain(first), first);
    assert.equal(handoff.retain(first), first);
    assert.throws(() => handoff.retain(acquisitionFailure(
      new Error('OtherRead'), 'not_started')),
    {message: 'InvalidAcquisitionEndHandoff'});
    assert.equal(handoff.outcome(new Error('Wrapped')).outcome, 'stopped');
  });
const declares = (node, name) => node.type === 'VariableDeclaration' &&
  node.declarations.some(value => value.id.name === name);

test('acquired Effect publication reuses transferred Source evidence and admits only legacy wire inputs', () => {
  const text = readFileSync(new URL('./local-values-plan.mjs', import.meta.url), 'utf8');
  const declaration = parse(text, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(node => node.declaration?.id?.name === 'acquiredMultiEffectPublicationPlan').declaration;
  const node = declaration.body.body.find(node => declares(node, 'sourceEvidence')).declarations[0].init;
  const original = {}, legacy = {}, limits = {}, calls = [];
  const sources = [{sourceEvidence: original, sourceEvidenceWire: 'not-reparsed'}, {sourceEvidenceWire: 'legacy-wire'}];
  const control = {admitRunEvidence(name, wire, actualLimits) {
    assert.equal(name, 'source_evidence'); assert.equal(wire, 'legacy-wire');
    assert.strictEqual(actualLimits, limits); calls.push('legacy'); return legacy;
  }};
  const values = new Function('sources', 'control', 'limits', 'return (' + text.slice(node.start, node.end) + ');')(sources, control, limits);
  assert.strictEqual(values[0], original); assert.strictEqual(values[1], legacy); assert.deepEqual(calls, ['legacy']);
});

test('restored keyed publication uses the actual saved Source leaves and refuses changed direct evidence', () => {
  const left = {source: {identity: 'left-evidence'}, logicalRelationCid: 'left'},
    right = {source: {identity: 'right-evidence'}, logicalRelationCid: 'right'},
    keyed = {source: {identity: 'keyed-evidence'}, logicalRelationCid: 'keyed'};
  const moon = {clientProgramCapturedSourceLogicalCid: value => value};
  const direct = [left, right].map(value => ({captured: {identity: value.logicalRelationCid}, sourceEvidence: value.source}));
  assert.strictEqual(selectRestoredKeyedSource(moon, [keyed, right, left], direct), keyed);
  assert.throws(() => selectRestoredKeyedSource(moon, [keyed, right, left], [{...direct[0], sourceEvidence: right.source}, direct[1]]),
    {message: 'RestoredModelSourceOriginalsUnavailable'});
  assert.throws(() => selectRestoredKeyedSource(moon, [keyed, keyed, left], direct), {message: 'RestoredModelSourceOriginalsUnavailable'});
});

// Execute the imported private continuation with the same nominal capture
// port. Only the selected test module substitutes that port.
async function effectModelGroupFixture({foreignRecord = false, pendingSecond = false, keyed = false} = {}) {
  const selections = Object.freeze([0, 1].map(index => Object.freeze({graph: {index}, occurrence: {},
    providerBinding: {}, observeAccount: () => accounts[index]})));
  const accounts = [{}, {}], contexts = [], events = [], plan = {compiled: {}, runDefinition: {}};
  let secondClosed = !pendingSecond, invalid = false;
  const components = selections.map((selection, index) => Object.freeze({provider: {},
    bindOriginal(context) {assert.strictEqual(context.selected, selection); contexts[index] = context; return components[index];},
    hasFailure: () => false, failure: () => undefined}));
  const preparations = Object.freeze(selections.map((selection, index) => Object.freeze({selection,
    component: components[index], scope: {}, control: {}, compiled: plan.compiled, runDefinition: plan.runDefinition})));
  const originalPreparation = Object.freeze({components: preparations});
  const captures = [{capture: {}}], sourceEvidence = {}, evidence = [{sourceEvidence}];
  const sourceClosureOriginal = {}, keyedObservation = {}, capturedInput = {};
  const continuation = index => ({entry: slot => slot === index ? {index} : undefined,
    async authorize() {events.push(['authorize', index]); return {status: 'waiting_checkpoint', checkpoint: index};},
    async close() {events.push(['close-journal', index]); return true;},
    async cleanup() {events.push(['retry-journal', index]); return true;}, cleanupPending: () => false});
  const modelController = {discover: () => foreignRecord ? [{inventory: {taskIndex: 9, scopeCid: 'foreign'}}] : [],
    async open(options) {
      const index = selections.findIndex(selection => selection.graph === options.selected.graph); assert(index >= 0);
      assert.strictEqual(options.originalPreparation, preparations[index]);
      assert.strictEqual(options.selected.providerBinding, selections[index].providerBinding);
      assert.strictEqual(options.selected.observeAccount(), accounts[index]);
      assert.strictEqual(options.sourceContinuation, sourceClosure); events.push(['journal', index]); return continuation(index);
    }};
  const sourceClosure = {}, sourceContinuation = {async retainAll() {events.push(['source-closure']); return sourceClosure;}};
  const moon = {clientProgramInferPlanBoundary(graph) {return {_0: graph.index};},
    clientProgramEffectCompilationResultNames: () => ['answer'],
    clientProgramEffectComposedModelKeyedAcquisition(prepared, graph) {
      assert(selections.some(selection => selection.graph === graph));
      return {$tag:1, _0: graph === selections[0].graph ? keyedObservation : undefined};
    }};
  const control = {runDefinitionRunId: () => 'component-run',
    composedInferSourcesFor(occurrence, original) {
      assert.strictEqual(original, sourceClosureOriginal);
      assert.strictEqual(occurrence, selections[1].occurrence);
      return keyed ? original : undefined;
    },
    admitComposedInferSources(occurrence, actualCaptures, originals, scope, start, end, lookup) {
      assert(selections.some(selection => selection.occurrence === occurrence));
      assert.strictEqual(actualCaptures, captures); assert.strictEqual(originals[0], sourceEvidence);
      assert.deepEqual([scope, start, end], ['scope', 'start', 'end']);
      assert.strictEqual(lookup, keyed && occurrence === selections[0].occurrence ? keyedObservation : undefined);
      events.push(['sources']); return sourceClosureOriginal;
    }};
  function openCapture({operation, sourceEvidence: originals, captureOnly}) {
    const index = operation.index; assert.equal(captureOnly, true); assert.strictEqual(originals[0], sourceEvidence);
    return {custody: {async close() {events.push(['close-capture', index]); return index !== 1 || secondClosed;},
      async cleanup() {events.push(['retry-capture', index]); return index !== 1 || secondClosed;},
      cleanupPending: () => index === 1 && !secondClosed},
    configureModelJournal() {events.push(['configure', index]);},
    async persistSettlement(settlement, entry) {assert.equal(settlement.index, index); assert.equal(entry.index, index); events.push(['settled', index]);}};
  }
  const create = await loadAcquiredEffectModelGroup({openNodeInferCaptureCustody: openCapture});
  const group = create({moon, acquired: {prepared: {}, compilation: {}, control, authorityScopeCid: 'scope'},
    infer: {components: selections}, originalModelComponents: components,
    originalModelSelection: {components: selections}, originalPreparation, plan, modelController,
    sourceContinuation, current() {if (invalid) throw new Error('OriginalCurrentLost');}});
  return {group, contexts, events, sourceClosureOriginal, capturedInput, prime: () => group.prime(),
    bind() {
      group.bind({captures, evidence, captureStartedAt: 'start', captureCompletedAt: 'end',
        ...(keyed ? {keyedFamily: {observation:keyedObservation, capturedInput, evidence:{source:sourceEvidence}}} : {})});
      for (const [index, context] of contexts.entries()) context.retainOperation({index,
        preparedCallSet: () => ({}), pendingSettlement: () => ({index}), settlementSlot: () => index});
    }, settle() {secondClosed = true;}, revoke() {invalid = true;}};
}

test('plural Effect routes equal local slots by original task and retains each pending capture on same cleanup retry', async () => {
  const f = await effectModelGroupFixture({pendingSecond: true}); await f.prime(); f.bind();
  for (const task of [1, 0]) assert.deepEqual(await f.group.handlePause({task, slot: task, status: 'waiting'}),
    {action: 'waiting_checkpoint', checkpoint: task});
  assert.deepEqual(await f.group.handlePause({task: 1, slot: 1, status: 'settling'}), {action: 'resume'});
  assert.deepEqual(f.events.filter(event => event[0] === 'journal'), [['journal', 1], ['journal', 0]]);
  assert.equal(await f.group.cleanup(true), false); assert.equal(f.group.cleanupPending(), true);
  f.settle(); assert.equal(await f.group.cleanup(true), true); assert.equal(f.group.cleanupPending(), false);
  assert.equal(f.events.filter(event => event[0] === 'close-capture' && event[1] === 0).length, 1);
  assert.equal(f.events.filter(event => event[0] === 'retry-capture' && event[1] === 1).length, 1);
});

test('plural Effect rejects foreign saved inventory and lost current before journal admission', async () => {
  const foreign = await effectModelGroupFixture({foreignRecord: true});
  await assert.rejects(foreign.prime(), /ModelResumeForeignInventory/u);
  assert.deepEqual(foreign.events, []);
  const changed = await effectModelGroupFixture(); await changed.prime(); changed.bind(); changed.revoke();
  await assert.rejects(changed.group.handlePause({task: 0, slot: 0, status: 'waiting'}), /OriginalCurrentLost/u);
  assert.equal(changed.events.some(event => event[0] === 'journal'), false);
});


test('plural Effect downstream Model retains original Source provenance and consumes its own Result rather than an earlier keyed input', async () => {
  const f = await effectModelGroupFixture({keyed:true}); await f.prime(); f.bind();
  assert.equal(f.events.filter(event => event[0] === 'sources').length, 0,
    'binding retains the original continuation before preparing Source inputs');
  const first = f.contexts[0].prepareSourceContext();
  const second = f.contexts[1].prepareSourceContext();
  assert.equal(f.events.filter(event => event[0] === 'sources').length, 1);
  assert.strictEqual(first.sources, f.sourceClosureOriginal);
  assert.strictEqual(second.sources, f.sourceClosureOriginal);
  assert.strictEqual(first.capturedInput, f.capturedInput);
  assert.equal(second.capturedInput, undefined);
  assert.strictEqual(f.contexts[0].prepareSourceContext(), first);
  assert.strictEqual(f.contexts[1].prepareSourceContext(), second);
  assert.equal(f.events.filter(event => event[0] === 'sources').length, 1,
    'the same prepared Source context is reused without another admission');
  assert.equal(await f.group.cleanup(true), true);
});


test('plural persisted publication retirement preserves both original pending Model children', async () => {
  const f = await effectModelGroupFixture({pendingSecond: true});
  await f.prime(); f.bind();
  assert.equal(await f.group.retirePublication(), true);
  assert.equal(f.group.cleanupPending(), true);
  assert.equal(f.events.some(value => value[0] === 'close-capture' || value[0] === 'close-journal'), false);
  assert.equal(await f.group.cleanup(true), false);
  f.settle();
  assert.equal(await f.group.cleanup(true), true);
  assert.equal(f.group.cleanupPending(), false);
});
