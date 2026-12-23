import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import * as runtime from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {admitEnvironment as admitStandaloneEnvironment,
  prepare as prepareStandalone,
  compileTasks as compileStandaloneTasks, taskResultSchema,
  privateTaskCompilationWires} from '../../packages/run-host-core/index.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
test('installed Local execution context preserves the version-first SHA-256 preimage', () => {
  const control = runtimeCore(runtime).publicationControl;
  for (const scope of [cid('a'), cid('b'), 'scope"\n日本語']) {
    const original = JSON.stringify({version: 'actql-installed-local-context/0.1', authority_scope_cid: scope});
    assert.equal(control.installedLocalExecutionContextCid(scope), 'sha256:' +
      createHash('sha256').update(original, 'utf8').digest('hex'));
  }
});

const read = path => readFile(new URL(path, import.meta.url), 'utf8');

test('compiled task Plan binds an internal filtered JOIN edge', async () => {
  const document = await read('./fixtures/segmented-join-program.json');
  const environmentWire = await read(
    '../../packages/sdk/fixtures/values.environment.json');
  const environmentBody = JSON.parse(environmentWire);
  const environment = admitStandaloneEnvironment(
    canonicalText(environmentBody), environmentBody.evidence_bundle_cid,
    {rela: true});
  const owner = prepareStandalone(document, 'json', environment);
  const compiled = compileStandaloneTasks(owner);
  const plan = JSON.parse(privateTaskCompilationWires(compiled).executablePlan);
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
    const document = await read('./fixtures/segmented-results-program.json');
    const environmentBody = JSON.parse(await read(
      '../../packages/sdk/fixtures/values.environment.json'));
    const environment = admitStandaloneEnvironment(
      canonicalText(environmentBody), environmentBody.evidence_bundle_cid,
      {rela: true});
    const owner = prepareStandalone(document, 'json', environment);
    const compiled = compileStandaloneTasks(owner);
    assert.deepEqual(taskResultSchema(owner, compiled, 'answer').fields,
      ['a', 'd']);
    assert.deepEqual(taskResultSchema(owner, compiled, 'last').fields,
      ['a']);
    const plan = JSON.parse(privateTaskCompilationWires(compiled)
      .executablePlan);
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
