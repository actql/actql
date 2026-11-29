import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {sgaRoleSourceOracle} from './sga-source-role-oracle.mjs';
type OriginalGroup = Record<string, unknown>;
type SubgraphCase = {name: string; text: string; format: string; results?: unknown; sourceReadCount?: number};
const old = JSON.parse(readFileSync(new URL(
  '../reviews/2026-10-11-with-carrier-cutover/p2-sga-public-original.json', import.meta.url), 'utf8')) as {
    snapshots: Record<string, OriginalGroup>;
  };

function projectCurrentSubgraphProfile(group: OriginalGroup) {
  const refusals = group.subgraphSourceRefusals as SubgraphCase[];
  const successes = group.subgraphSourceSuccesses as SubgraphCase[];
  const archived = refusals.filter(item => item.name === 'subgraph-task-profile-bound');
  assert.equal(archived.length, 1);
  assert.ok(!successes.some(item => item.name === archived[0].name));
  const machine = successes.find(item => item.name === 'subgraph-json-nodes');
  assert.ok(machine && machine.results !== undefined && machine.sourceReadCount === 0);
  // The larger original now fits the selected finite profile. The archived
  // machine control independently selects the same two node rows and schema.
  group.subgraphSourceRefusals = refusals.filter(item => item !== archived[0]);
  group.subgraphSourceSuccesses = [{
    ...archived[0], results: machine.results, sourceReadCount: machine.sourceReadCount,
  }, ...successes];
}

for (const [family, original] of Object.entries(old.snapshots)) {
  test('SGA source role cutover retains full independent ' + family + ' obligations', async () => {
    const expected = structuredClone(original);
    function visit(value: unknown) {
      if (!value || typeof value !== 'object') return;
      if ('text' in value && typeof value.text === 'string' &&
          (!('format' in value) || value.format !== 'json')) value.text = sgaRoleSourceOracle(value.text);
      for (const child of Object.values(value)) visit(child);
    }
    visit(expected);
    if (family === 'subgraph-source-input') projectCurrentSubgraphProfile(expected);
    if (family === 'graph-delta-json-source') {
      assert.ok(typeof expected.graphDeltaJsonSource === 'string');
      expected.graphDeltaJsonSource = sgaRoleSourceOracle(expected.graphDeltaJsonSource);
    }
    const actual = JSON.parse(JSON.stringify(await import('./fixtures/' + family + '.mjs')));
    assert.deepEqual(actual, expected);
  });
}
