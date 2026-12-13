import assert from 'node:assert/strict';
import test from 'node:test';
import {captureOrdinarySourceOriginals, ordinarySourceDescriptors, verifyOrdinarySourceBinding} from './ordinary-source-binding.mjs';
import {boundSourceInventoryFixture} from './fixtures/ordinary-source-binding.fixture.mjs';
type Fixture = ReturnType<typeof boundSourceInventoryFixture>;
type Occurrence = Fixture['acquisitions'][number];
type MutableSource = Partial<Occurrence['checkedSource']> & {sourceInput?: string[]; extra?: boolean};
type MutableOccurrence = Omit<Occurrence, 'checkedSource' | 'physicalBinding' | 'installationBinding'> & {
  checkedSource: MutableSource; computeTask?: number; extra?: boolean;
  physicalBinding?: Partial<Occurrence['physicalBinding']> | string[];
  installationBinding?: Partial<Occurrence['installationBinding']> & {extra?: boolean};
  readTuple: Occurrence['readTuple'] & {extra?: boolean};
};
type MutableInventory = Omit<Fixture, 'acquisitions'> & {acquisitions: MutableOccurrence[]};
type Mutation = (inventory: MutableInventory) => void;

function capture(value: MutableInventory) {
  return captureOrdinarySourceOriginals(value.acquisitions.map(({checkedSource, readTuple, physicalBinding,
    installationBinding, ...occurrence}) => ({
    occurrence, prepared: {checkedSource, readTuple, physicalBinding},
    adapter: {ordinaryRecoveryBinding: () => installationBinding},
  })), value.environmentCid);
}

test('ordinary bound inventory retains two opaque installed targets and exact data strings', () => {
  const value = boundSourceInventoryFixture();
  const original = capture(value);
  assert.equal(original.originals.acquisitions.length, 2);
  assert.equal(JSON.parse(original.legacyInventory).acquisitions[0].physicalBinding.path, 'e\u0301/%2F');
  value.acquisitions[0].physicalBinding.path = 'é/%2F';
  const changed = capture(value);
  assert.notEqual(original.originals.acquisitions[0].physical_binding_cid,
    changed.originals.acquisitions[0].physical_binding_cid);
  assert.deepEqual(original.originals.acquisitions[1], changed.originals.acquisitions[1]);
});

for (const [label, change] of [
  ['occurrence extra', v => {v.acquisitions[0].extra = true;}],
  ['ordinary coordinate replacement', v => {v.acquisitions[1].task = 0;}],
  ['binding missing', v => {delete v.acquisitions[0].installationBinding;}],
  ['binding extra', v => {v.acquisitions[0].installationBinding!.extra = true;}],
  ['registration missing', v => {delete v.acquisitions[0].installationBinding!.connectorRegistration;}],
  ['revision empty', v => {v.acquisitions[0].installationBinding!.connectorRevision = '';}],
  ['binding CID replaced by raw value', v => {v.acquisitions[0].installationBinding!.bindingCid = 'raw';}],
  ['target missing', v => {delete v.acquisitions[0].physicalBinding;}],
  ['target empty', v => {v.acquisitions[0].physicalBinding = {};}],
  ['target replaced by array', v => {v.acquisitions[0].physicalBinding = ['records'];}],
  ['checked Source extra', v => {v.acquisitions[0].checkedSource.extra = true;}],
  ['checked Source missing', v => {delete v.acquisitions[0].checkedSource.sourceViewContractCid;}],
  ['read tuple extra', v => {v.acquisitions[0].readTuple.extra = true;}],
  ['read action replacement', v => {v.acquisitions[0].readTuple.operation = 'effect';}],
] satisfies readonly (readonly [string, Mutation])[]) {
  test(`ordinary bound inventory refuses ${label}`, () => {
    const value = boundSourceInventoryFixture(); change(value);
    assert.throws(() => capture(value), {code: 'InstalledSourcePreparationMismatch'});
  });
}
test('ordinary bound capture refuses malformed original target DATA', () => {
  const value: MutableInventory = boundSourceInventoryFixture();
  value.acquisitions[0].physicalBinding = {path: Number.POSITIVE_INFINITY} as unknown as MutableOccurrence['physicalBinding'];
  assert.throws(() => capture(value));
  value.acquisitions[0].physicalBinding = {path: '\ud800'} as MutableOccurrence['physicalBinding'];
  assert.throws(() => capture(value));
});

// These are descriptor/provenance controls, not execution of the row owner.
function retainedSources() {
  return boundSourceInventoryFixture().acquisitions.map(item => {
    const {stage, input, task, installationBinding, ...prepared} = item;
    const original = Object.freeze(structuredClone(installationBinding));
    return {occurrence: {stage, input, task}, prepared,
      adapter: {ordinaryRecoveryBinding(candidate: typeof prepared) {
        assert.equal(candidate, prepared); return original;
      }} as {ordinaryRecoveryBinding?: (candidate: typeof prepared) => typeof original}};
  });
}
test('ordinary descriptor projection keeps bindings with their original preparation and port', () => {
  const sources = retainedSources(), descriptors = ordinarySourceDescriptors(sources);
  assert.deepEqual(descriptors, boundSourceInventoryFixture().acquisitions);
  for (let index = 0; index < 2; index++) {
    verifyOrdinarySourceBinding(sources[index].adapter, sources[index].prepared,
      descriptors[index].installationBinding);
  }
  assert.throws(() => verifyOrdinarySourceBinding(sources[1].adapter, sources[1].prepared,
    descriptors[0].installationBinding), {code: 'InstalledSourcePreparationMismatch'});
});
for (const field of ['connectorId', 'connectorRegistration', 'connectorRevision', 'bindingCid'] as const) {
  test(`ordinary dispatch refuses changed original ${field}`, () => {
    const [source] = retainedSources();
    const original = structuredClone(boundSourceInventoryFixture().acquisitions[0].installationBinding);
    original[field] = field === 'bindingCid' ? `sha256:${'d'.repeat(64)}` : 'foreign';
    assert.throws(() => verifyOrdinarySourceBinding(source.adapter, source.prepared, original),
      {code: 'InstalledSourcePreparationMismatch'});
  });
}
test('ordinary projection refuses mixed capabilities and absent owner on saved bound material', () => {
  const sources = retainedSources(); delete sources[1].adapter.ordinaryRecoveryBinding;
  assert.throws(() => ordinarySourceDescriptors(sources), {code: 'InstalledSourcePreparationMismatch'});
  assert.throws(() => verifyOrdinarySourceBinding(sources[1].adapter, sources[1].prepared,
    boundSourceInventoryFixture().acquisitions[1].installationBinding),
  {code: 'InstalledSourcePreparationMismatch'});
});
test('ordinary legacy descriptors are unchanged when neither adapter issues a bound preparation', () => {
  const sources = retainedSources();
  for (const source of sources) delete source.adapter.ordinaryRecoveryBinding;
  const expected: MutableOccurrence[] = boundSourceInventoryFixture().acquisitions;
  for (const item of expected) delete item.installationBinding;
  assert.deepEqual(ordinarySourceDescriptors(sources), expected);
});

test('ordinary Whole inventory keeps original Input coordinates without Query identity fields', () => {
  const value: MutableInventory = boundSourceInventoryFixture();
  for (const [index, item] of value.acquisitions.entries()) {
    const {requirementCid: _requirement, inputContractCid: program, outputContractCid: parameters, ...source} = item.checkedSource;
    item.checkedSource = {...source, sourceInput: [program!, parameters!]};
    item.stage = 3;
    item.input = index;
    item.computeTask = 7;
  }
  const original = capture(value);
  assert.deepEqual(original.originals.acquisitions.map(item => item.coordinates), [[3, 0, 0, 7], [3, 1, 1, 7]]);
  assert(original.originals.acquisitions.every(item => item.whole_input && item.selection_cids.length === 2));
  for (const change of [
    v => {v.acquisitions[0].checkedSource.requirementCid = 'sha256:' + 'a'.repeat(64);},
    v => {v.acquisitions[0].checkedSource.sourceInput!.pop();},
    v => {v.acquisitions[0].computeTask = -1;},
  ] satisfies readonly Mutation[]) {
    const changed = structuredClone(value); change(changed);
    assert.throws(() => capture(changed), {code: 'InstalledSourcePreparationMismatch'});
  }
});
