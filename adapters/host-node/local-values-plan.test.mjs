import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {admitFixtureEnvironment, host} from '../../scripts/fixtures/source-program.fixture.mjs';
import {checked} from '../host-common/runtime-result.mjs';

const read = path => readFile(new URL(path, import.meta.url), 'utf8');

async function compileFixture(file) {
  const document = await read(file);
  const body = JSON.parse(await read('../../packages/sdk/fixtures/values.environment.json'));
  const environment = admitFixtureEnvironment({wire: canonicalText(body), evidenceCid: body.evidence_bundle_cid});
  const program = checked(host.clientValuesHostPrepare(document, 'json', environment, undefined, undefined));
  const tasks = checked(host.clientValuesHostCompileTasks(program));
  return {program, tasks, plan: JSON.parse(host.clientValuesHostTaskPlanWire(tasks))};
}

test('compiled task Plan binds an internal filtered JOIN edge', async () => {
  const {plan} = await compileFixture('./fixtures/segmented-join-program.json');
  const filtered = plan.nodes.find(node => node.pipeline.steps.some(step =>
    step.op === 'REL.where'));
  const joined = plan.nodes.find(node => node.pipeline.steps.some(step =>
    step.op === 'REL.join'));
  assert.ok(filtered);
  assert.ok(joined);
  assert.deepEqual(filtered.pipeline.steps.map(step => step.op),
    ['REL.where']);
  assert.deepEqual(Object.keys(filtered.input_contracts), ['input_0']);
  assert.deepEqual(joined.pipeline.steps.map(step => step.op),
    ['REL.join', 'REL.select']);
  assert.deepEqual(Object.keys(joined.input_contracts),
    ['input_0', 'input_1']);
  assert.deepEqual(joined.pipeline.steps[0].in,
    ['input_0', 'input_1']);
  assert.ok(plan.data_edges.some(edge =>
    edge.from.node_id === filtered.node_id &&
    edge.from.port === filtered.pipeline.output &&
    edge.to.node_id === joined.node_id && edge.to.port === 'input_0'));
  assert.deepEqual(plan.root_refs, [{name: 'answer',
    ref: {node_id: joined.node_id, port: joined.pipeline.output},
    role: 'requested_result'}]);
});

test('each segmented Result root uses its own physical task schema',
  async () => {
    const {program, tasks, plan} = await compileFixture('./fixtures/segmented-results-program.json');
    const names = host.clientValuesHostTaskResultNames(tasks);
    assert.deepEqual(names, ['answer', 'last']);
    for (const [index, name] of names.entries()) {
      const [cid, wire, ...fields] = checked(host.clientValuesHostTaskResultSchema(program, index));
      assert.match(cid, /^sha256:[0-9a-f]{64}$/);
      assert.deepEqual(Object.keys(JSON.parse(wire)).sort(), fields);
      assert.deepEqual(fields, name === 'answer' ? ['a', 'd'] : ['a']);
    }
    const roots = Object.fromEntries(plan.root_refs.map(root =>
      [root.name, root.ref]));
    assert.deepEqual(Object.keys(roots), ['answer', 'last']);
    assert.notDeepEqual(roots.answer, roots.last);
    for (const name of ['answer', 'last']) {
      const node = plan.nodes.find(node => node.node_id === roots[name].node_id);
      assert.ok(node);
      assert.equal(roots[name].port, node.pipeline.output);
    }
  });
