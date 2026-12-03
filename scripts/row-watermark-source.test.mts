import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {rowWatermarkSourceSuccesses as successes,rowWatermarkSourceRefusals as refusals} from './fixtures/row-watermark-source-input.mjs';
test('row watermark independent controls distinguish equality and prefix-only late rows',()=>{
  assert.equal(successes.length,8);
  assert.equal(refusals.length,6);
  for(let i=0;i<successes.length;i+=2){
    const json = successes[i], text = successes[i + 1];
    assert.ok('answer' in json.results);
    const answer = json.results.answer;
    const program = JSON.parse(json.text) as {stages: {steps: {assert_rows?: unknown; select?: string[]}[]}[]};
    assert.deepEqual(text.results, {main: answer});
    assert.equal(answer.columns.length,5);
    assert.ok(answer.columns.every(c=>c.contract.nullable===false));
    assert.deepEqual(program.stages[0].steps.at(-1)?.select,answer.columns.map(c=>c.name));
  }
  const result = (name: string) => {
    const item = successes.find(c => c.name === 'row-watermark-json-' + name);
    assert.ok(item && 'answer' in item.results, name);
    return item.results.answer;
  };
  assert.deepEqual(result('fixed-mark').rows.map(r=>r.watermark_late),[false,false,false]);
  assert.deepEqual(result('prefix-mark').rows.map(r=>r.watermark_late),[false,true,false]);
  assert.deepEqual(result('prefix-drop').rows.map(r=>r.id),[1,3]);
  assert.deepEqual(result('empty').rows,[]);
  assert.deepEqual(result('empty').columns,result('prefix-mark').columns);
  assert.equal(new Set([...successes,...refusals].map(c=>c.name)).size,14);
});
