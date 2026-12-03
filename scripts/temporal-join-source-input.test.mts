import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {temporalJoinSourceSuccesses as normal,temporalJoinSourceRefusals as refused} from './fixtures/temporal-join-source-input.mjs';

test('temporal controls retain independent left/inner values, full schema, limits and zero acquisition',()=>{
  assert.equal(normal.length,12); assert.equal(refused.length,9);
  for(const suffix of ['asof-left','asof-inner','interval-left','interval-inner']) {
    const triple=normal.filter(c=>c.name.endsWith(suffix)); assert.equal(triple.length,3);
    const expected = triple[0]?.results.answer;
    assert(expected);
    for(const c of triple) {
      const resultName=c.format==='json'?'answer':'main';
      const result = c.results[resultName];
      assert(result);
      assert.equal(c.sourceReadCount,0);
      assert.deepEqual(c.results,{[resultName]:expected});
      assert.deepEqual(result.columns.map(column=>column.name),['id','value']);
    }
  }
  const first = normal[0];
  assert(first?.results.answer);
  assert.deepEqual(first.results.answer.rows,[{id:1,value:7},{id:2,value:8},{id:3,value:null}]);
  const originalInterval = normal.find(c=>c.name==='temporal-json-interval-left');
  assert(originalInterval);
  const interval=JSON.parse(originalInterval.text);
  assert.equal(interval.stages[0].steps[2].interval_join.max_output_rows,3);
  assert.equal(JSON.parse(first.text).stages[0].steps[2].asof_join.tolerance,12);
});
