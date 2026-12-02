import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {sgaRoleSourceOracle} from './sga-source-role-oracle.mjs';
type OriginalGroup = Record<string, unknown>;
const old = JSON.parse(readFileSync(new URL('../reviews/2026-10-11-with-carrier-cutover/p2-sga-public-original.json', import.meta.url), 'utf8')) as {snapshots: Record<string, OriginalGroup>};
for (const [family, original] of Object.entries(old.snapshots)) {
  test('SGA source role cutover retains full independent ' + family + ' obligations', async () => {
    const expected = structuredClone(original);
    function visit(value: unknown) {
      if (!value || typeof value !== 'object') return;
      const record = value as Record<string, unknown>;
      if (typeof record.text === 'string' && record.format !== 'json')
        record.text = sgaRoleSourceOracle(record.text);
      for (const child of Object.values(value)) visit(child);
    }
    visit(expected);
    if (family === 'graph-delta-json-source')
      expected.graphDeltaJsonSource = sgaRoleSourceOracle(expected.graphDeltaJsonSource as string);
    const actual = JSON.parse(JSON.stringify(await import('./fixtures/' + family + '.mjs')));
    assert.deepEqual(actual, expected);
  });
}
