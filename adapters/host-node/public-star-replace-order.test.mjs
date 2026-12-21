import assert from 'node:assert/strict';
import {mkdir, mkdtemp} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {connect} from '@actql/node';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';

const number = {type: 'number', nullable: false};
const input = {
  parameterDeclarations: {items: {type: 'array', nullable: false, max_items: 2, items: number}},
  parameters: {items: [1, 2]},
};
const source = 'WITH t AS (SELECT x, 30 - x * 10 AS y FROM UNNEST(@items) AS x) ';

async function fixture(t) {
  const parent = new URL('../../_build/star-replace-order/', import.meta.url);
  await mkdir(parent, {recursive: true});
  const directory = join(await mkdtemp(new URL('local-', parent)), 'host');
  t.diagnostic(`Star replacement ORDER Host evidence: ${directory}`);
  await adoptValuesHost(directory, {resultNames: ['main']});
  const client = await connect({mode: 'local', installation: {directory}});
  t.after(async () => {
    await client.close();
    // Retain the signed Host artifacts for failed and final source review.
  });
  return client;
}

for (const item of [
  {
    name: 'same-name aggregate',
    projections: ['* REPLACE (SUM(x) AS x)', 'SUM(x) AS x, y', 'SUM(x) AS `x`, y'],
    // Independently derived from rows {x:1,y:20}, {x:2,y:10}.
    expected: [{x: 1, y: 20}, {x: 2, y: 10}],
  },
  {
    name: 'simultaneous replacement input',
    projections: ['* REPLACE (SUM(y) AS x, y + 1 AS y)',
      'SUM(y) AS x, y + 1 AS y', 'SUM(y) AS `x`, y + 1 AS y'],
    expected: [{x: 10, y: 11}, {x: 20, y: 21}],
  },
]) {
  test(`local SQL star REPLACE ORDER preserves ${item.name}`, {timeout: 90_000}, async t => {
    const client = await fixture(t);
    const cases = [[item.projections[0], 'x'], [item.projections[0], '`x`'],
      [item.projections[1], '`x`'], [item.projections[2], '`x`']];
    for (const [index, [projection, order]] of cases.entries()) {
      const text = `${source}SELECT ${projection} FROM t GROUP BY y ORDER BY ${order}`;
      const run = await client.startSource(text, {format: 'sql', submissionRef: client.newSubmission({nonce: `case-${index}`}), ...input});
      const state = await run.wait({signal: AbortSignal.timeout(15_000)});
      assert.equal(state.status, 'succeeded', text + ': ' + JSON.stringify(state));
      const result = run.result('main');
      assert.deepEqual(await result.all(), item.expected, text);
      // SUM retains its declared nullable result contract; the key stays non-null.
      assert.deepEqual((await result.describe()).columns,
        [{name: 'x', contract: {type: 'number', nullable: true}},
          {name: 'y', contract: number}], text);
    }
  });
}
