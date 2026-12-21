import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import type {Client} from '@actql/node';

export async function checkCurrentGraph(client: Client, suffix: string) {
  const program = JSON.parse(readFileSync(new URL('./graph-parallel.json', import.meta.url), 'utf8'));
  const execution = await client.startSource(JSON.stringify(program),
    {format: 'json', requestId: 'packed-graph-' + suffix});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const result = execution.result('answer');
  assert.deepEqual((await result.describe()).columns,
    [{name: 'key', contract: {type: 'number', nullable: false}}]);
  const reader = result.rows();
  assert.deepEqual(await Array.fromAsync(reader), [{key: 10}, {key: 11}]);
  assert.equal(reader.state(), 'complete');

  program.id = 'packed-graph-trail';
  program.stages[0].steps.splice(3, 1,
    {from: 'g', match_nodes: {definition: 'N', label: 'Node',
      bindings: {identity: 'element'}, where: 'true', fields: ['element']},
    as: 'seeds'},
    {from: 'g', traverse: {start: {from: 'seeds', id: 'element'},
      direction: 'out', min_hops: 2, max_hops: 2, path_mode: 'trail',
      emit: 'paths'}, as: 'paths'});
  program.stages[0].results.out = {from: 'paths', fields: ['hop_count']};
  const trail = await client.startSource(JSON.stringify(program),
    {format: 'json', requestId: 'packed-property-trail-' + suffix});
  assert.equal((await trail.wait()).status, 'succeeded');
  // Distinct edge keys permit both ordered two-hop permutations.
  assert.deepEqual(await trail.result('answer').all(),
    [{hop_count: 2}, {hop_count: 2}]);
}
