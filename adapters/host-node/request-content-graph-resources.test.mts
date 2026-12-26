import assert from 'node:assert/strict';
import test from 'node:test';
import {createContentInferenceControls} from '../host-common/runtime-content-inference-control.mjs';

type InferenceMoon = Parameters<typeof createContentInferenceControls>[0];
type GraphFixtureRuntime = {-readonly [Name in keyof InferenceMoon]?: InferenceMoon[Name]};
function contentInference(moon: GraphFixtureRuntime, serializationPlanTokens: WeakMap<object, unknown>) {
  return createContentInferenceControls(moon as InferenceMoon, {
    serializationPlanTokens, serializationGenerationTokens: new WeakMap(),
    compiledRunResult: result => result,
    compiledContent() {assert.fail('unexpected compiled Content lookup');},
    token() {assert.fail('unexpected definition lookup');},
  });
}

test('acquired Content Graph forwards same Request without borrowing an external policy or legacy issuer', () => {
  const parent = {}, input = {}, contracts = {}, prepared = {}, graph = {}, tokens = new WeakMap();
  const options = {task: 1, step: 3, maxRows: 3, maxBytes: 4096,
    resultDataPolicy: new Proxy({}, {get() {throw new Error('acquired policy is an original checked Source');}})};
  let calls = 0;
  const moon: GraphFixtureRuntime = {
    clientProgramPrepareRequestAcquiredSerializationGraph(...args) {
      assert.equal(this, moon); calls++;
      assert.deepEqual(args, [parent, input, 1, 3, 3, 4096, false, contracts]);
      return graph;
    },
    clientProgramAcquiredSerializationPlanComponent() {throw new Error('legacy issuer');},
    clientProgramSerializationPlanGraphWire(value) {assert.equal(value, graph); return 'same-original-wire';},
  };
  const control = contentInference(moon, tokens);
  const construct = () =>
    control.prepareCheckedClientRequestAcquiredSerializationGraph(parent, input, contracts, prepared, options, true);
  const selected = construct();
  assert.equal(tokens.get(selected), graph); assert.equal(calls, 1);
  delete moon.clientProgramPrepareRequestAcquiredSerializationGraph;
  assert.throws(construct,
    /Request acquired Content Graph constructor unavailable/);
  assert.equal(calls, 1);
});

test('Effect Content forwards its original Model occurrence through both native Request constructors', () => {
  for (const acquired of [false, true]) {
    const parent = {}, input = {}, contracts = {}, prepared = {}, occurrence = {}, graph = {};
    const options = {task: 0, step: 1, maxRows: 3, maxBytes: 128,
      resultDataPolicy: {kind: 'data_policy', cid: 'policy-cid', wire: 'policy-wire'}};
    const serializationPlanTokens = new WeakMap(); let calls = 0;
    const moon: GraphFixtureRuntime = {clientProgramSerializationPlanGraphWire(value) {assert.equal(value, graph); return 'same-graph';}};
    const name = acquired ? 'clientProgramPrepareRequestModelAcquiredSerializationGraph'
      : 'clientProgramPrepareRequestModelSerializationGraph';
    moon[name] = function (...actual: unknown[]) {
      assert.equal(this, moon); calls++;
      assert.deepEqual(actual, [parent, input, occurrence, 0, 1,
        ...(acquired ? [] : ['policy-cid', 'policy-wire']), 3, 128, false, contracts]);
      return graph;
    };
    const control = contentInference(moon, serializationPlanTokens);
    const construct = () => acquired
      ? control.prepareCheckedClientRequestAcquiredSerializationGraph(parent, input, contracts,
        prepared, options, true, occurrence)
      : control.prepareCheckedClientRequestSerializationGraph(parent, input, contracts,
        prepared, options, true, occurrence);
    const selected = construct();
    assert.equal(serializationPlanTokens.get(selected), graph); assert.equal(calls, 1);
    delete moon[name];
    assert.throws(construct, /constructor unavailable/);
    assert.equal(calls, 1);
  }
});
