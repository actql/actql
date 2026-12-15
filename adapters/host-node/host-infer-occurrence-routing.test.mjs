import assert from 'node:assert/strict';
import test from 'node:test';
import {installModelProviders} from './installed-model.mjs';
import {
  clientNodeRouteModelOccurrences,
  clientNodeSelectModelGroup,
} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

test('a single composed INFER occurrence retains its original identity after two Sources', () => {
  const occurrence = Object.freeze({});
  let selected = 0;
  clientNodeRouteModelOccurrences([occurrence], actual => {
    assert.strictEqual(actual, occurrence);
    selected++;
  }, () => assert.fail('One occurrence cannot select a group'));
  assert.equal(selected, 1);
});

test('the absence of an INFER occurrence stays absent instead of inventing a Model selection', () => {
  clientNodeRouteModelOccurrences([], () => assert.fail('No Model occurrence'),
    () => assert.fail('No Model group'));
});

function selectGroup(selections) {
  let selected = 0, result;
  const occurrences = selections.map(() => ({}));
  clientNodeRouteModelOccurrences(occurrences, actual => {
    assert.strictEqual(actual, occurrences[selected]);
    result = selections[selected++];
  }, actual => {
    assert.strictEqual(actual, occurrences);
    result = clientNodeSelectModelGroup(undefined, actual, undefined, occurrence => {
      assert.strictEqual(occurrence, occurrences[selected]);
      return selections[selected++];
    }, () => undefined);
  });
  assert.equal(selected, selections.length);
  return result;
}
function installedQuantities() {
  const entry = {providerId: 'models/packed', invoke() {assert.fail('No Model dispatch');},
    validatePrompt: () => true,
    quantityCapacity: {limits: {tokens: 66n, costUnits: 0n, durationMs: 1000n},
      perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}}};
  const moon = {clientProgramInstallModelProvider() {return {};}};
  return installModelProviders(moon, () => [entry]).get('models/packed').quantityCapacity;
}

test('checked Model group retains the SAME installed quantity original without computing another limit', () => {
  const quantityCapacity = installedQuantities();
  assert(Object.isFrozen(quantityCapacity)); assert(Object.isFrozen(quantityCapacity.limits));
  const components = [{graph: {}, quantityCapacity}, {graph: {}, quantityCapacity}];
  const selected = selectGroup(components);
  assert.equal(selected.quantityCapacity, quantityCapacity);
  assert.equal(selected.quantityCapacity.limits, quantityCapacity.limits);
  assert.deepEqual(selected.components, components);
  assert.deepEqual(selected.graph, components.map(component => component.graph));
});

test('group quantity forwarding does not combine distinct equal registrations or fill an absent declaration', () => {
  const quantityCapacity = installedQuantities(), other = installedQuantities();
  assert.notEqual(quantityCapacity, other); assert.deepEqual(quantityCapacity, other);
  for (const quantities of [[quantityCapacity, other], [quantityCapacity, undefined],
    [undefined, quantityCapacity], [undefined, undefined]]) {
    const selected = selectGroup(quantities.map(quantityCapacity => ({graph: {}, quantityCapacity})));
    assert.equal(selected.quantityCapacity, undefined);
  }
});

test('singular Model selection keeps its installed quantity original and selected object unchanged', () => {
  const selection = Object.freeze({graph: {}, quantityCapacity: installedQuantities()});
  assert.equal(selectGroup([selection]), selection);
});
