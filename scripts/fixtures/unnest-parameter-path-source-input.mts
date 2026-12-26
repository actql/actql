// Independently authored parameter/property/UNNEST controls. NULL containers
// yield no rows; NULL elements and duplicates retain their original offsets.
import type {PublicQuerySuccess, FixtureRefusal} from './public-query-input.mjs';

const item = {type: 'object', nullable: true, fields: {
  id: {type: 'number', nullable: false}, label: {type: 'string', nullable: true},
}};
const declarations = {payload: {type: 'object', nullable: true, fields: {
  nested: {type: 'object', nullable: true, fields: {
    items: {type: 'array', nullable: true, max_items: 3, items: item},
  }},
}}};
const parameters = {payload: {nested: {items: [{id: 2, label: 'kept'}, null, {id: 2, label: null}]}}};
const columns = [{name: 'id', contract: {type: 'number', nullable: true}},
  {name: 'label', contract: {type: 'string', nullable: true}},
  {name: 'position', contract: {type: 'number', nullable: false}}];
const expected = [{id: 2, label: 'kept', position: 0},
  {id: null, label: null, position: 1}, {id: 2, label: null, position: 2}];
const arrayProjection = {from: 'seed', derive: {array: {property: {value: {property: {
  value: {$param: 'payload'}, name: 'nested'}}, name: 'items'}}}};

export const unnestParameterPathProgram = {version: 'actql/0.1', id: 'fixture.unnest.parameter_path',
  params: declarations, stages: [{id: 'main', inputs: {}, steps: [
    {as: 'seed', values: {schema: {unit: {type: 'boolean', nullable: false}}, rows: [{unit: true}]}},
    arrayProjection,
    {unnest: {column: 'array', as: 'element', with_index: 'position'}},
    {derive: {id: {property: {value: {field: 'element'}, name: 'id'}},
      label: {property: {value: {field: 'element'}, name: 'label'}}}},
    {sort: [{field: 'position', dir: 'asc', nulls: 'first'}]},
    {select: ['id', 'label', 'position'], as: 'selected'},
  ] as const, results: {rows: {from: 'selected', fields: ['id', 'label', 'position']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
const sql = 'SELECT element.*, position FROM UNNEST(@payload.nested.items) element WITH OFFSET position ORDER BY position';
const success = (name: string, text = sql,
  extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess => ({name: 'unnest-parameter-path-' + name,
  format: 'sql', text, parameterDeclarations: declarations, parameters, columns, expected,
  sourceReadCount: 0, sourceReadSessionCount: 0, ...extra});
export const unnestParameterPathSuccesses = [
  success('json-control', JSON.stringify(unnestParameterPathProgram), {format: 'json', parameterDeclarations: undefined}),
  success('sql'),
  success('case-insensitive-receiver', sql.replace('@payload', '@PAYLOAD')),
  success('quoted-receiver', sql.replace('@payload', '@`PAYLOAD`')),
  success('case-insensitive-members', sql.replace('.nested.items', '.NESTED.ItEmS')),
  success('quoted-case-insensitive-members', sql.replace('.nested.items', '.`NESTED`.`ITEMS`')),
  success('pipe', 'FROM UNNEST(@payload.nested.items) element WITH OFFSET position |> SELECT element.*, position |> ORDER BY position', {format: 'aql-text'}),
  success('quoted-parentheses', 'SELECT * FROM UNNEST(((@payload).`nested`).`items`) element WITH OFFSET position ORDER BY position'),
  success('null-parent', sql, {parameters: {payload: null}, expected: []}),
  success('null-container', sql, {parameters: {payload: {nested: null}}, expected: []}),
  success('null-array', sql, {parameters: {payload: {nested: {items: null}}}, expected: []}),
  success('empty-array', sql, {parameters: {payload: {nested: {items: []}}}, expected: []}),
];
const mixedDeclarations = {payload: {...declarations.payload, fields: {
  Nested: {...declarations.payload.fields.nested, fields: {
    Items: declarations.payload.fields.nested.fields.items,
  }},
}}};
const mixedParameters = {payload: {Nested: {Items: parameters.payload.nested.items}}};
const mixedProgram = {...structuredClone(unnestParameterPathProgram), params: mixedDeclarations};
mixedProgram.stages[0].steps[1].derive.array.property.name = 'Items';
mixedProgram.stages[0].steps[1].derive.array.property.value.property.name = 'Nested';
unnestParameterPathSuccesses.push(
  success('mixed-declaration-json-control', JSON.stringify(mixedProgram), {
    format: 'json', parameterDeclarations: undefined, parameters: mixedParameters,
  }),
  success('mixed-declaration-members', sql, {
    parameterDeclarations: mixedDeclarations, parameters: mixedParameters,
  }),
);
const collisionDeclarations = {payload: {...declarations.payload, fields: {
  ...declarations.payload.fields, NESTED: declarations.payload.fields.nested,
}}};
const collisionParameters = {payload: {...parameters.payload, NESTED: parameters.payload.nested}};
const refusal = (name: string, text = sql,
  extra: Partial<FixtureRefusal> = {}): FixtureRefusal => ({name: 'unnest-parameter-path-refusal-' + name,
  format: 'sql', text, parameterDeclarations: declarations, parameters, ...extra});
export const unnestParameterPathRefusals = [
  refusal('undeclared', sql, {parameterDeclarations: undefined, expectedCode: 'ClientProgramParameterUndeclared'}),
  refusal('unknown-property', sql.replace('.items)', '.missing)'), {expectedCode: 'ClientProgramInvalidInput'}),
  refusal('non-array', sql.replace('.nested.items)', '.nested)'), {expectedCode: 'ClientProgramInvalidInput'}),
  refusal('bound', sql, {parameters: {payload: {nested: {items: [null, null, null, null]}}}}),
  refusal('field-type', sql, {parameters: {payload: {nested: {items: [{id: 'wrong', label: null}]}}}}),
  refusal('member-case-collision', sql, {parameterDeclarations: collisionDeclarations,
    parameters: collisionParameters, expectedCode: 'ClientProgramInvalidInput'}),
];
