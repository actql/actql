export const modelEffectRows = [{id: 'a00000000000002', risk: 'high', next_name: 'review-required'}];
export const modelEffectWrites = [{path: '/services/data/v62.0/sobjects/Test_Record__c/a00000000000002',
  body: {Name: 'review-required'}}];

export function modelEffectProgram(mapping: Readonly<{target: string; mappingRef: string}>) {
  return {version: 'actql/0.1', id: 'public-model-effect',
    stages: [{id: 'classify', inputs: {}, steps: [
      {values: {schema: {id: {type: 'string', nullable: false}, score: {type: 'number', nullable: false}},
        rows: [{id: 'a00000000000001', score: 100}, {id: 'a00000000000002', score: 200}]}, as: 'input'},
      {assert_rows: {unique_by: ['id']}},
      {infer: {contract: 'model-task:composition-risk.v1', key: 'id',
        input: {score: {field: 'score'}}, on_non_success: 'outcomes'}, as: 'captured'},
      {filter: {eq: [{field: 'outcome'}, {literal: 'ok'}]}},
      {derive: {risk: {property: {value: {field: 'value'}, name: 'risk'}}}},
      {filter: {eq: [{field: 'risk'}, {literal: 'high'}]}},
      {derive: {next_name: {literal: 'review-required'}}},
      {select: ['id', 'risk', 'next_name'], as: 'updates'},
    ], results: {rows: {from: 'updates', fields: ['id', 'risk', 'next_name']}},
    effects: {save: {update: {target: mapping.target, mapping: mapping.mappingRef,
      from: {result: 'rows'}, id: 'id', set: {Name: {field: 'next_name'}}}}}}],
    results: {answer: {from: {stage: 'classify', result: 'rows'}}}};
}
