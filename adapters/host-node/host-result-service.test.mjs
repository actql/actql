import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import resultRecipe from './host-result-service-recipe.cjs';
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';

// These support DATA and actual-statement/Store counters issue no operational
// original, authorization or Ledger. The ordinary Root cases are separate.
function recipe() {
  const control = {}, journal = {sharedControl: control}, source = {}, compute = {};
  return {control, journal, source, compute,
    value: resultRecipe.declareHostResultServiceRecipe(control, journal, source, compute)};
}
const options = directory => ({directory, storeAuthorityCid: 'sha256:' + 'a'.repeat(64),
  capacityBytes: 536870912, maxObjectBytes: 10000000, maxObjects: 10000,
  maxContractNodes: 10000, maxContractDepth: 64});
const controlFixture = () => ({...Object.fromEntries(['admit', 'recordTransition', 'deliveryTransition',
  'deliverySuccessValid', 'trustedClockNotBefore', 'recordAllowsCommit', 'effectFreeCommitValid']
  .map(name => [name, () => assert.fail(name + ' unused')])), publicationCapacityFits: () => true});

test('Result recipe retains original shared declarations without a backed amount or refill', () => {
  const f = recipe(), r = f.value;
  assert.strictEqual(r.sharedControl, f.control); assert.strictEqual(r.journal, f.journal);
  assert.strictEqual(r.sourceCompute, f.source); assert.strictEqual(r.sourceFreeCompute, f.compute);
  assert(Object.isFrozen(r)); assert.equal(r.numericalBackingClaim, false);
  assert.equal(r.allocationSuccessGuaranteed, false); assert.equal(r.refilledOnClose, false);
  assert.equal(Object.hasOwn(r, 'conditionalWireHistory'), false);
  assert.equal(Object.hasOwn(r, 'maxHostOperations'), false);
  assert.equal(Object.hasOwn(r, 'maxStoreOperations'), false);
  assert.throws(() => resultRecipe.declareHostResultServiceRecipe({}, f.journal, f.source, f.compute));
});

test('Store selection preserves finite selected policy without treating default equality as ownership', () => {
  const {value: r} = recipe(), directory = '/selected/original/publication';
  const selected = r.selectStoreArguments(options(directory), directory);
  assert.equal(selected.capacityBytes, 536870912); assert(Object.isFrozen(selected));
  let entered = 0;
  const getter = options(directory); Object.defineProperty(getter, 'maxObjectBytes', {get() {entered++; return 1;}});
  const proxy = new Proxy({}, {ownKeys() {entered++; return [];}});
  for (const bad of [getter, proxy, {...options(directory), extra: undefined},
    {...options(directory), maxObjects: 2147483648}, {...options(directory), maxObjectBytes: 0},
    {...options(directory), maxContractDepth: 65}, {...options(directory), capacityBytes: NaN},
    {...options(directory), privateEvidenceKey: new Uint8Array(32)}]) {
    assert.throws(() => r.selectStoreArguments(bad, directory), {code: 'HostResultPublicationUnavailable'});
  }
  for (const bytes of [9999999, 10000000, 10000001]) {
    const selected = r.selectStoreArguments({...options(directory), maxObjectBytes: bytes,
      maxObjects: 10001, maxContractNodes: bytes}, directory);
    assert.equal(selected.maxObjectBytes, bytes);assert.equal(selected.maxObjects, 10001);
  }
  assert.equal(entered, 0);
});

test('actual Store refuses lost service currentness but closes through its same original without current', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-result-service-current-'));
  let current = true, reads = 0;
  const marker = new Error('OriginalResultServiceRetired');
  const store = await openLocalPublicationStore(options(directory), controlFixture(), undefined,
    undefined, undefined, () => {reads++; if (!current) throw marker;});
  const held = {requiredBytes: 1, objectCount: 1, maxObjectBytes: 1};
  assert.equal(store.publicationCapacitySupports(held), true);
  current = false;
  assert.throws(() => store.publicationCapacitySupports(held), error => error === marker);
  const before = reads;
  await store.close(); assert.equal(store.status().closed, true); assert.equal(reads, before);
  // The new physical test state stays at its original path after close.
});
