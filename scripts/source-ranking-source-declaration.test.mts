import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {sourceRankingSchemaWire, sourceRankingSchemaCid, sourceRankingFactsWire,
  sourceRankingFactsCid, sourceRankingViewSpecification} from './fixtures/source-ranking-source-declaration.mjs';
import {sourceRankingRows, sourceRankingPublicSuccesses, sourceRankingPublicRefusals}
  from './fixtures/source-ranking-public-input.mjs';

const hash = (wire: string) => 'sha256:' + createHash('sha256').update(wire).digest('hex');

test('original Source rows, schema and score facts have independent fixed identities', () => {
  assert.equal(hash(sourceRankingSchemaWire), sourceRankingSchemaCid);
  assert.equal(hash(sourceRankingFactsWire), sourceRankingFactsCid);
  const corpus = JSON.parse(readFileSync('portability/corpus/source-relation-scores.json', 'utf8'));
  assert.deepEqual(sourceRankingRows, corpus.controls.inputs);
  assert.deepEqual(JSON.parse(sourceRankingFactsWire), corpus.cases.find((item: {id: string}) => item.id === 'keys_and_scores').body);
  assert.equal(sourceRankingViewSpecification.views.length, 2);
  for (const view of sourceRankingViewSpecification.views) {
    assert.equal(view.schema_wire, sourceRankingSchemaWire);
    assert.equal(view.facts_wire, sourceRankingFactsWire);
  }
});

test('public JSON/text controls retain independent values, ordered schema and real Source counts', () => {
  const corpus = JSON.parse(readFileSync('portability/corpus/source-relation-scores.json', 'utf8'));
  assert.equal(sourceRankingPublicSuccesses.length, 6);
  for (const fixture of sourceRankingPublicSuccesses) {
    const control = fixture.name.endsWith('weighted') ? corpus.controls.weighted_sum : corpus.controls.max;
    assert.deepEqual(fixture.results.answer.rows, control.rows);
    assert.deepEqual(fixture.results.answer.columns, ['id', 'score', 'rank'].map(name =>
      ({name, contract: {type: 'number', nullable: false}})));
    assert.equal(fixture.sourceReadCount, 2);
    if (fixture.format === 'json') {
      const body = JSON.parse(fixture.text);
      assert.equal(body.stages.length, 3);
      for (const [index, resource] of ['left', 'right'].entries()) {
        const source = body.stages[index];
        assert.equal(source.id, `${resource}_source`);
        assert.deepEqual(source.inputs, {remote: {connector: 'score_fixture', resource}});
        assert.deepEqual(source.steps, [{from: 'remote', filter: 'true', as: 'all_rows'},
          {from: 'all_rows', select: ['id', 's'], as: 'captured'}]);
        assert.deepEqual(source.results, {rows: {from: 'captured', fields: ['id', 's']}});
      }
      // The complete consumer oracle is authored from the independent corpus,
      // not from sourceRankingControlProgram or a runtime-generated Program.
      const policy = fixture.name.endsWith('weighted')
        ? {weighted_sum: {left: corpus.controls.weighted_sum.left,
          right: corpus.controls.weighted_sum.right}}
        : 'max';
      const expectedConsumer = {id: 'main', inputs: {
        left: {result: {stage: 'left_source', result: 'rows'}},
        right: {result: {stage: 'right_source', result: 'rows'}},
      }, steps: [{from: 'left', merge_rankings: {with: 'right', by: [],
        candidate: 'id', score: 's', k: 3, score_policy: policy,
        score_contract: {domain: 'Relevance', normalization: 'Identity', range: [0, 1]}}, as: 'fused'},
      {from: 'fused', sort: [{field: 'rank', dir: 'asc', nulls: 'first'}]},
      {select: ['id', 'score', 'rank'], as: 'out'}],
      results: {rows: {from: 'out', fields: ['id', 'score', 'rank']}}};
      assert.deepEqual(body.stages[2], expectedConsumer);
      assert.deepEqual(body.results, {answer: {from: {stage: 'main', result: 'rows'}}});
      if (fixture.name.endsWith('weighted')) {
        for (const wrongPolicy of ['max', {weighted_sum: {left: 1, right: 1}}]) {
          const changed = structuredClone(body.stages[2]);
          changed.steps[0].merge_rankings!.score_policy = wrongPolicy;
          assert.throws(() => assert.deepEqual(changed, expectedConsumer),
            {code: 'ERR_ASSERTION'});
        }
      }
    }
  }
  assert.equal(sourceRankingPublicRefusals.length, 4);
  assert.ok(sourceRankingPublicRefusals.every(item => item.sourceReadCount === 0));
});
