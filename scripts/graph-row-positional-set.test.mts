import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {type GraphRowProgram, graphRowSourceSuccesses, graphRowSourceRefusals} from './fixtures/graph-row-source-input.mjs';

test('Graph row positional sets preserve authored NULL duplicates keys selectors and types', () => {
  const cases = new Map(graphRowSourceSuccesses.map(input => [input.name, input]));
  const named = (name: string) => {
    const fixture = cases.get(name);
    assert(fixture, name);
    return fixture;
  };
  const node = named('graph-row-node-set-json-control');
  assert.deepEqual(node.results.values.rows, [{value: null}, {value: null}, {value: 7}, {value: 8}]);
  for (const name of ['node-set-named', 'node-set-anonymous', 'node-set-unselected', 'node-set-data-head']) {
    assert.deepEqual(named('graph-row-' + name).results, node.results);
    assert.equal(named('graph-row-' + name).sourceReadCount, 0);
  }
  assert.deepEqual(named('graph-row-node-set-head').results, {main: node.results.values});
  const edge = named('graph-row-edge-set-json-control');
  assert.deepEqual(edge.results.values.rows, [{value: 10}, {value: 11}, {value: 11}, {value: 12}]);
  assert.deepEqual(named('graph-row-edge-set-anonymous').results, edge.results);
  const program: GraphRowProgram = JSON.parse(edge.text);
  const mapping = program.stages[0].steps.find(step => step.graph)?.graph;
  assert.deepEqual(mapping?.edges[0].key, ['part', 'edge_key']);
  assert.deepEqual(program.stages[0].steps.find(step => step.edge_rows)?.edge_rows, {definition: 'E'});
  assert.equal(node.results.values.columns[0].contract.nullable, true);
  assert.equal(edge.results.values.columns[0].contract.nullable, false);
  assert.deepEqual(named('graph-row-node-set-empty').results.values.rows, []);
  assert.equal(graphRowSourceRefusals.find(input => input.name.endsWith('set-anonymous-by-name'))?.expectedCode,
    'ClientProgramImplementationLimit');
  const privateField = graphRowSourceRefusals.find(input => input.name.endsWith('set-anonymous-private-field'));
  assert(privateField);
  assert.equal(privateField.expectedCode, 'ClientProgramInvalidInput');
  assert.ok(privateField.text.includes(') |> ORDER BY aql_set_anonymous_4'));
  assert.ok(!privateField.text.includes('DATA combined'),
    'inspect the set output scope, not a later ordinary Relation ORDER path');
});

test('Graph row set cases remain registered in ordinary and focused packed consumers', () => {
  const consumer = readFileSync(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const driver = readFileSync(new URL('./test-packed-public-query.mts', import.meta.url), 'utf8');
  assert.ok(consumer.includes('scopeInputs.successes.push(...graphRowSourceSuccesses)'));
  assert.ok(consumer.includes('scopeInputs.refusals.push(...graphRowSourceRefusals)'));
  assert.ok(consumer.includes('graphRowsOnly ? {successes: graphRowSourceSuccesses, refusals: graphRowSourceRefusals}'));
  assert.ok(driver.includes("runtimeEnvironment.ACTQL_TEST_GRAPH_ROWS_ONLY = '1'"));
});
