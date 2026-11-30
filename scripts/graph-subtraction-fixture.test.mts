import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import type {GraphFixtureSnapshot, GraphPresenceProgram, GraphProjection}
  from './fixtures/graph-delta-application.mjs';
import {subtractionScenario} from './fixtures/graph-subtraction.mjs';
const fixture: GraphPresenceProgram = JSON.parse(readFileSync(new URL('./fixtures/graph-presence.program.json',import.meta.url), 'utf8'));
function accepted(kind: string, projection?: GraphProjection) {
  const scenario = subtractionScenario(fixture, kind, projection);
  assert(scenario.failure === undefined, kind);
  return scenario;
}

test('subtraction authored removal and explicit transformation are not interchangeable', () => {
  const empty = accepted('self-remove');
  assert.deepEqual(JSON.parse(empty.expectedSnapshot).slice(3),[[],[]]);
  const equality = accepted('explicit-equality-keeps-nodes');
  const graph: GraphFixtureSnapshot = JSON.parse(equality.expectedSnapshot);
  assert.equal(graph[3].length,3); assert.deepEqual(graph[4],[]);
  assert.equal(equality.expectedRows[0].id.definition,'M');
  assert.equal(Object.hasOwn(equality.expectedRows[0],'p'),false);
  assert.equal(equality.expectedRows[1].p,7); assert.equal(equality.expectedRows[2].p,null);
});
test('subtraction endpoint closure removes edges without resurrecting their deleted node', () => {
  const scenario = accepted('remove-one-node-endpoint-closure');
  const graph: GraphFixtureSnapshot = JSON.parse(scenario.expectedSnapshot);
  assert.deepEqual(graph[3].map(record => record.key),[[3],[2,'a']]);
  assert.deepEqual(graph[4],[]);
  assert.deepEqual(scenario.delta.nodes.remove.map(record => record.key),[[3],[2,'a']]);
});
test('subtraction removes only the matching independently keyed parallel edge', () => {
  const scenario = accepted('keep-nodes-remove-one-parallel-edge','edge_rows');
  const graph: GraphFixtureSnapshot = JSON.parse(scenario.expectedSnapshot);
  assert.equal(graph[3].length,3);
  assert.deepEqual(graph[4].map(record => record.key),[[11,'a']]);
  assert.deepEqual(scenario.expectedRows.map(row => row.edge_key),[11]);
  const row = scenario.expectedRows[0];
  assert(row.src && row.dst);
  assert.deepEqual(row.src.key,[1,'a']);
  assert.deepEqual(row.dst.key,[2,'a']);
});
test('subtraction strategy names keep their numeric meaning and one-sided null stays null', () => {
  const sum = accepted('numeric-strategy-is-addition');
  assert.deepEqual(sum.expectedRows.map(row => Object.hasOwn(row,'p') ? row.p : 'absent'),['absent',14,null]);
  assert.equal(JSON.parse(sum.expectedSnapshot)[4].length,2);
  for (const kind of ['shared-payload-conflict','shared-null-numeric-rejected','endpoint-conflict-before-induced-closure']) {
    const rejected = subtractionScenario(fixture,kind);
    assert.equal(typeof rejected.failure,'string');
    assert.equal(Object.hasOwn(rejected,'expectedSnapshot'),false);
    assert.equal(Object.hasOwn(rejected,'expected'),false);
  }
});
test('subtraction empty right input preserves typed keys domain and declaration metadata', () => {
  const scenario = accepted('empty-right');
  const graph: GraphFixtureSnapshot = JSON.parse(scenario.expectedSnapshot);
  const right: GraphFixtureSnapshot = JSON.parse(scenario.rightSnapshot);
  assert.equal(graph[1],right[1]); assert.deepEqual(graph[2],right[2]);
  assert.deepEqual(right.slice(3),[[],[]]);
  assert.deepEqual(graph[3].map(record => [record.id.definition,record.key]),[['M',[3]],['N',[1,'a']],['N',[2,'a']]]);
  assert.deepEqual(graph[4].map(record => record.key),[[10,'a'],[11,'a']]);
  const subtraction = scenario.document.stages[0].steps[6].subtract_graphs;
  assert(subtraction && typeof subtraction === 'object' && 'with' in subtraction);
  assert.equal(subtraction.with,'right');
});
