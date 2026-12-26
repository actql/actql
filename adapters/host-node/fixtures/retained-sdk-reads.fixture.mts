import assert from 'node:assert/strict';
import type {TestContext} from 'node:test';
import {connectInProcess} from '../../../packages/sdk/host-port.mjs';
import {validClientBody} from '../../../packages/client-wire/index.mjs';
import type {ClientHostOperation} from '../../../packages/client-wire/index.js';
import {originalExplanationRun as ref} from '../../../scripts/fixtures/explanation-facts-vectors.mjs';
import {cid} from '../../../scripts/fixtures/interactive-run-control-vectors.mjs';
import {effectfulStaticExplanationFixture} from '../../../scripts/fixtures/effectful-static-plan-vectors.mjs';

const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'structural-explanation', capabilities: [], limits: {
    maxReadWireBytes: 65536, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 2048}};

// All three views refer to the same independently authored Plan and Map.
const original = effectfulStaticExplanationFixture();
const plan = original.plan.computation.plan_view;
export const projectedContext = {version: 'actql-run-explanation-context-view/0.1', run_ref: ref,
  explanation: {state: 'projected', view: {...original, plan}}};
export const projectedFacts = {version: 'actql-run-explanation-view/0.1', run_ref: ref,
  explanation: {state: 'projected', facts: original.facts}};

const [producer, consumer] = plan.logical_map.steps;
const input = consumer.ports[0];
export const selector = {step: {by: 'id', step_id: consumer.step_id}, role: 'input', input_port_id: input.port_id} as const;
export const sample = {
  state: 'available',
  source: {run_ref: ref, compiled_plan_cid: plan.compiled_plan_cid, logical_map_cid: plan.logical_map.self_cid,
    step_id: consumer.step_id, role: 'input', port_id: input.port_id, carrier: input.carrier,
    carrier_contract_cid: input.carrier_contract_cid,
    source_generation_cid: cid('5'), original_capture_cid: cid('6'),
    producer: {kind: 'logical_output', step_id: producer.step_id, output_port_id: producer.ports[1].port_id}},
  capture: {strategy: 'execution_prefix', sampled_items: '1',
    total: {kind: 'unknown', unit: 'rows', reason: 'count_not_observed'},
    completeness: 'partial', truncation: 'unknown',
    emission_provenance_cid: cid('7'), sample_ref_cid: cid('8'), receipt_cid: cid('9')},
  data: {version: 'actql-sample-relation/0.1', kind: 'relation', schema_cid: cid('e'),
    ordering_evidence_cid: null, columns: [{position: 0, name: 'n', value_contract_cid: cid('f'), required: true}],
    rows: [[{presence: 'present', value_contract_cid: cid('f'), value: 7}]]},
};

// The SDK receives authored replies through the same physical port as Local.
// Only a single read may consume each reply, including a rejected reply.
export async function attachSavedRun(t: TestContext) {
  const operations: ClientHostOperation[] = [];
  let reply: unknown;
  const controller = new AbortController();
  const stopped = new Error('Stop just this read');
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation, body, signal) {
      operations.push(operation);
      if (operation === 'connect') return profile;
      assert.ok('ref' in body);
      assert.deepEqual(body.ref, ref);
      if (operation === 'attach') return {ref: body.ref, durability: 'volatile', revision: 0};
      assert.ok(validClientBody(operation, body));
      if (operation === 'run-sample') {
        assert.ok('selector' in body);
        assert.deepEqual(body.selector, selector);
      }
      if (signal !== undefined) {
        assert.equal(signal, controller.signal);
        controller.abort(stopped);
      }
      return structuredClone(reply);
    },
  });
  t.after(async () => {
    await client.close();
    assert.deepEqual(operations, []);
  });
  assert.equal(typeof client.explain, 'function');
  assert.equal(Reflect.get(client, 'explainContext'), undefined);
  const requested = structuredClone(ref);
  const run = await client.attach(requested);
  requested.namespaceId = 'another-namespace';
  assert.deepEqual(run.ref, ref);
  assert.deepEqual(operations.splice(0), ['connect', 'attach']);
  async function read<T>(operation: 'run-explanation' | 'run-explanation-context' | 'run-sample',
      response: unknown, invoke: () => Promise<T>) {
    reply = response;
    try { return await invoke(); }
    finally {
      reply = undefined;
      assert.deepEqual(operations.splice(0), [operation]);
    }
  }
  return {run, read, signal: controller.signal, stopped};
}
