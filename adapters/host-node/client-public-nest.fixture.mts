import assert from 'node:assert/strict';
import {realpath} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {open} from '../../packages/node/index.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';

type Input = {id: number; key: number | null};
const fields = ['id', 'key'];
const schema = {id: {type: 'number', nullable: false}, key: {type: 'number', nullable: true}};

function input(id: string, rows: readonly Input[]) {
  return {id, inputs: {}, steps: [
    {values: {schema, rows}, as: 'seed'},
    {sort: [{id: 'desc'}], as: 'ordered'},
  ], results: {rows: {from: 'ordered', fields}}};
}

const program = {
  version: 'actql/0.1', id: 'public-nest', stages: [
    input('parents', [{id: 1, key: 10}, {id: 2, key: 10}, {id: 3, key: null}, {id: 4, key: 20}]),
    input('children', [{id: 5, key: 10}, {id: 7, key: 10}, {id: 9, key: null}]),
    {id: 'main', inputs: {parents: {result: {stage: 'parents', result: 'rows'}},
      children: {result: {stage: 'children', result: 'rows'}}}, from: 'parents', steps: [
      {nest: {with: 'children', on: [{left: 'key', right: 'key'}], into: 'items',
        fields: [{child: 'id'}], max_items: 2}, as: 'grouped'},
      {sort: [{id: 'asc'}], as: 'ordered'},
    ], results: {nested: {from: 'ordered', fields: ['id', 'items']}}},
  ], results: {answer0: {from: {stage: 'main', result: 'nested'}}},
};
const expected = [
  {id: 1, items: [{child: 7}, {child: 5}]},
  {id: 2, items: [{child: 7}, {child: 5}]},
  {id: 3, items: []},
  {id: 4, items: []},
];

export function registerPublicNestResult(getOpen: () => typeof open) {
  test('Node Local publishes ordered Nest rows and reopens the same saved Result', async () => {
    const scratch = await createOwnedScratch({parent: await realpath(tmpdir()), prefix: 'actql-public-nest-',
      label: 'public Nest result'});
    const stateDir = join(scratch.path, 'host');
    let starts = 0;
    const openOriginal = () => getOpen()({stateDir, installation: {authorization: {observe(event) {
      if (event === 'physical_start_reserved') starts++;
    }}}});
    const first = await (async () => {
      await using client = await openOriginal();
      const execution = await client.start(program);
      const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.deepEqual(await execution.result('answer0').all(), expected);
      return {ref: execution.ref, runId: state.run_id};
    })();
    assert(starts > 0);
    const originalStarts = starts;
    {
      await using client = await openOriginal();
      const execution = await client.attach(first.ref);
      assert.deepEqual(execution.ref, first.ref);
      assert.equal((await execution.status()).run_id, first.runId);
      assert.deepEqual(await execution.result('answer0').all(), expected);
    }
    assert.equal(starts, originalStarts);
    scratch.passed();
    scratch.close();
  });
}
