import type {PublicQuerySuccess} from './public-query-input.mjs';

type Success = Omit<PublicQuerySuccess, 'expected' | 'columns'> & {
  expected: readonly Readonly<Record<string, unknown>>[];
  columns: NonNullable<PublicQuerySuccess['columns']>;
};
type Refusal = Pick<PublicQuerySuccess,
  'name' | 'format' | 'text' | 'parameters' | 'parameterDeclarations'> & {expectedCode?: string};

// Independent Programs, contracts and rows authored from typed-access and
// per-call collection ordering. No runtime output generates these expectations.
import {aggregateOrderParameterSuccesses, aggregateOrderParameterRefusals}
  from './aggregate-order-parameter-source-input.mjs';
const number = {type: 'number', nullable: false};
const nullableNumber = {...number, nullable: true};
const string = {type: 'string', nullable: true};
const payload = {type: 'object', nullable: true, fields: {score: nullableNumber}};
const other = {type: 'object', nullable: false, fields: {score: number}};
const parameterDeclarations = {p1: payload, p2: payload, p3: payload, p4: payload,
  o1: other, o2: other, o3: other, o4: other};
const parameters = {p1: {score: 20}, p2: {score: 10}, p3: null, p4: {score: null},
  o1: {score: 5}, o2: {score: 30}, o3: {score: 15}, o4: {score: 25}};
const sourceRows = [{id: 2, amount: 10}, {id: 1, amount: 20},
  {id: 3, amount: null}, {id: 4, amount: 40}, {id: 2, amount: 10}, {id: 0, amount: 99}];
const data = 'WITH objects AS (SELECT id, '
  + "CASE WHEN id = 1 THEN 'a' WHEN id = 2 THEN 'b' WHEN id = 3 THEN 'c' ELSE NULL END AS name, "
  + 'CASE WHEN id = 1 THEN @p1 WHEN id = 2 THEN @p2 WHEN id = 3 THEN @p3 ELSE @p4 END AS payload, '
  + 'CASE WHEN id = 1 THEN @o1 WHEN id = 2 THEN @o2 WHEN id = 3 THEN @o3 ELSE @o4 END AS other '
  + 'FROM records WHERE id > 0) ';
const column = (name: string, contract: Readonly<Record<string, unknown>> = string) => ({name, contract});
const parameterCase = (prefix: string) => ({case: {when: [
  {when: {eq: [{field: 'id'}, {literal: 1}]}, then: {$param: prefix + '1'}},
  {when: {eq: [{field: 'id'}, {literal: 2}]}, then: {$param: prefix + '2'}},
  {when: {eq: [{field: 'id'}, {literal: 3}]}, then: {$param: prefix + '3'}},
], else: {$param: prefix + '4'}}});
export const aggregatePropertyOrderProgram = {version: 'actql/0.1',
  id: 'fixture.aggregate_property_order', params: parameterDeclarations,
  stages: [{id: 'capture', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
    steps: [{from: 'remote', filter: {gt: [{field: 'id'}, {literal: 0}]}},
      {select: ['id'], as: 'captured'}] as const,
    results: {source: {from: 'captured', fields: ['id']}}},
  {id: 'main', inputs: {records: {result: {stage: 'capture', result: 'source'}}},
    steps: [{from: 'records', derive: {
      name: {case: {when: [
        {when: {eq: [{field: 'id'}, {literal: 1}]}, then: {literal: 'a'}},
        {when: {eq: [{field: 'id'}, {literal: 2}]}, then: {literal: 'b'}},
        {when: {eq: [{field: 'id'}, {literal: 3}]}, then: {literal: 'c'}},
      ], else: {literal: null}}}, payload: parameterCase('p'), other: parameterCase('o')}},
    {select: ['id', 'name', 'payload', 'other']},
    {derive: {key: {property: {name: 'score', value: {field: 'payload'}}}}},
    {group: {by: [], aggregates: {names: {fn: 'string_agg', field: 'name',
      order_by: [{field: 'key', dir: 'asc', nulls: 'last'},
        {field: 'id', dir: 'asc', nulls: 'first'}], max_bytes: 65536, delimiter: '|'}}}, as: 'out'}] as const,
    results: {rows: {from: 'out', fields: ['names']}}}] as const,
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
export const aggregateDefaultDelimiterProgram = {
  ...aggregatePropertyOrderProgram, id: 'fixture.aggregate_default_delimiter',
  stages: [aggregatePropertyOrderProgram.stages[0], {
    ...aggregatePropertyOrderProgram.stages[1],
    steps: [...aggregatePropertyOrderProgram.stages[1].steps.slice(0, 3),
      {group: {by: [], aggregates: {names: {fn: 'string_agg', field: 'name',
        order_by: [{field: 'key', dir: 'asc', nulls: 'last'},
          {field: 'id', dir: 'asc', nulls: 'first'}], max_bytes: 65536, delimiter: ','}}}, as: 'out'}] as const,
  }] as const,
};
export const aggregatePropertyOrderArrayProgram = {
  ...aggregatePropertyOrderProgram, id: 'fixture.aggregate_property_array_order',
  stages: [aggregatePropertyOrderProgram.stages[0], {
    ...aggregatePropertyOrderProgram.stages[1],
    steps: [...aggregatePropertyOrderProgram.stages[1].steps.slice(0, 2),
      {assert_rows: {unique_by: ['id']}},
      {sort: [{field: 'id', dir: 'asc', nulls: 'first'}]}, {take: 4},
      {derive: {key: {property: {name: 'score', value: {field: 'payload'}}}}},
      {group: {by: [], aggregates: {ids: {fn: 'array_agg', field: 'id',
        order_by: [{field: 'key', dir: 'asc', nulls: 'last'},
          {field: 'id', dir: 'asc', nulls: 'first'}], max_items: 1000000}}}, as: 'out'}] as const,
    results: {rows: {from: 'out', fields: ['ids']}},
  }] as const,
};
const success = (name: string, tail: string, extra: Partial<Success> = {}): Success => ({name: 'aggregate-property-order-' + name,
  format: 'aql-text', text: data + tail, parameterDeclarations, parameters, sourceRows,
  sourceReadSessionCount: 1, expected: [{names: 'b|b|a|c'}], columns: [column('names')], ...extra});
export const aggregatePropertyOrderSuccesses = [
  success('independent-json', '', {format: 'json', text: JSON.stringify(aggregatePropertyOrderProgram),
    parameterDeclarations: undefined}),
  success('sql', "SELECT STRING_AGG(name, '|' ORDER BY payload.score NULLS LAST, id) AS names FROM objects"),
  success('parenthesized-receiver', "SELECT STRING_AGG(name, '|' ORDER BY (payload).score NULLS LAST, id) AS names FROM objects"),
  success('parenthesized-qualified-receiver', "FROM objects AS before |> AGGREGATE STRING_AGG(name, '|' ORDER BY ((before.payload)).`score` NULLS LAST, id) AS names"),
  success('parenthesized-range-collision', ', colliding AS (SELECT id, name, payload, other, other.score AS score FROM objects) '
    + "SELECT STRING_AGG(name, '|' ORDER BY (payload.payload).score NULLS LAST, id) AS names FROM colliding AS payload"),
  success('parenthesized-receiver-empty', "SELECT STRING_AGG(name, '|' ORDER BY (payload).score NULLS LAST, id) AS names FROM objects", {
    sourceRows: [], expected: [{names: null}],
  }),
  success('pipe-qualified', "FROM objects AS before |> AGGREGATE STRING_AGG(name, '|' ORDER BY `before`.`payload`.`score` NULLS LAST, id) AS names"),
  success('per-call-opposite-order', "SELECT STRING_AGG(name, '|' ORDER BY payload.score NULLS LAST, id) AS names, "
    + "STRING_AGG(name, '|' ORDER BY payload.score DESC NULLS FIRST, id) AS reverse FROM objects", {
    expected: [{names: 'b|b|a|c', reverse: 'c|a|b|b'}], columns: [column('names'), column('reverse')],
  }),
  success('current-and-snapshot', 'FROM objects AS before |> SET payload = other '
    + "|> AGGREGATE STRING_AGG(name, '|' ORDER BY payload.score, id) AS `current`, "
    + "STRING_AGG(name, '|' ORDER BY before.payload.score NULLS LAST, id) AS previous", {
    expected: [{current: 'a|c|b|b', previous: 'b|b|a|c'}], columns: [column('current'), column('previous')],
  }),
  success('input-over-sibling', "SELECT COUNT(*) AS payload, STRING_AGG(name, '|' ORDER BY payload.score NULLS LAST, id) AS names FROM objects", {
    expected: [{payload: 5, names: 'b|b|a|c'}], columns: [column('payload', number), column('names')],
  }),
  success('filtered-input', "SELECT STRING_AGG(name, '|' ORDER BY payload.score NULLS LAST, id) AS names FROM objects WHERE name != 'c' AND id <= 2", {expected: [{names: 'b|b|a'}]}),
  success('empty-global', "SELECT STRING_AGG(name, '|' ORDER BY payload.score NULLS LAST, id) AS names FROM objects", {
    sourceRows: [], expected: [{names: null}],
  }),
  success('default-independent-json', '', {format: 'json',
    text: JSON.stringify(aggregateDefaultDelimiterProgram), parameterDeclarations: undefined,
    expected: [{names: 'b,b,a,c'}],
  }),
  success('default-sql', 'SELECT STRING_AGG(name ORDER BY payload.score NULLS LAST, id) AS names FROM objects',
    {expected: [{names: 'b,b,a,c'}]}),
  success('default-pipe', 'FROM objects |> AGGREGATE STRING_AGG(name ORDER BY payload.score NULLS LAST, id) AS names',
    {expected: [{names: 'b,b,a,c'}]}),
  success('explicit-empty-delimiter', "SELECT STRING_AGG(name, '' ORDER BY payload.score NULLS LAST, id) AS names FROM objects",
    {expected: [{names: 'bbac'}]}),
  success('default-filter', 'SELECT STRING_AGG(name WHERE id <= 2 ORDER BY payload.score NULLS LAST, id) AS names FROM objects',
    {expected: [{names: 'b,b,a'}]}),
  success('default-empty', 'SELECT STRING_AGG(name ORDER BY payload.score NULLS LAST, id) AS names FROM objects',
    {sourceRows: [], expected: [{names: null}]}),
  success('default-all-null', 'SELECT STRING_AGG(name ORDER BY payload.score NULLS LAST, id) AS names FROM objects',
    {sourceRows: [{id: 4, amount: 40}], expected: [{names: null}]}),
  success('delimiter-chunks-sql', "SELECT STRING_AGG(name, '' /* separator */ \"|\" '''''' ORDER BY payload.score NULLS LAST, id) AS names FROM objects"),
  success('delimiter-chunks-pipe-raw', "FROM objects |> AGGREGATE STRING_AGG(name, r'\\n' '\\r' ORDER BY payload.score NULLS LAST, id) AS names", {
    // The raw chunk contributes a backslash plus n; the next decoded chunk
    // contributes CR. Neither is LF or a normalized spelling of the other.
    expected: [{names: 'b\\n\rb\\n\ra\\n\rc'}],
  }),
  success('delimiter-chunks-decomposed', "SELECT STRING_AGG(name, 'e' '\\u0301' WHERE id > 0 ORDER BY payload.score NULLS LAST, id) AS names FROM objects", {
    expected: [{names: 'be\u0301be\u0301ae\u0301c'}],
  }),
  // ARRAY_AGG requires actual key evidence. The author supplies the existing
  // assertion and a bounded input; the Frontend never invents either condition.
  success('independent-array-json', '', {format: 'json',
    text: JSON.stringify(aggregatePropertyOrderArrayProgram), parameterDeclarations: undefined,
    sourceRows: sourceRows.filter((row, index) => index !== 4),
    expected: [{ids: [2, 1, 3, 4]}], columns: [column('ids',
      {type: 'array', nullable: false, items: number})],
  }),
  success('keyed-array', 'FROM objects |> ASSERT UNIQUE BY (id) |> ORDER BY id |> LIMIT 4 '
    + '|> AGGREGATE ARRAY_AGG(id IGNORE NULLS ORDER BY payload.score NULLS LAST, id) AS ids', {
    sourceRows: sourceRows.filter((row, index) => index !== 4),
    expected: [{ids: [2, 1, 3, 4]}], columns: [column('ids',
      {type: 'array', nullable: false, items: number})],
  }),
];
export const aggregatePropertyOrderRefusals: Refusal[] = [
  "SELECT STRING_AGG(name, '|' ORDER BY payload.missing, id) AS names FROM objects",
  "SELECT STRING_AGG(name, '|' ORDER BY id.score, id) AS names FROM objects",
  "FROM objects AS old |> AS current |> AGGREGATE STRING_AGG(name, '|' ORDER BY old.payload.score, id) AS names",
  "SELECT STRING_AGG(name, '|' ORDER BY names, id) AS names FROM objects",
  "SELECT STRING_AGG(name, 1 ORDER BY id) AS names FROM objects",
  "SELECT STRING_AGG(name, @p1 ORDER BY id) AS names FROM objects",
  "SELECT STRING_AGG(name, ORDER BY id) AS names FROM objects",
  "SELECT STRING_AGG(name, 'a'\"b\" ORDER BY id) AS names FROM objects",
  "SELECT STRING_AGG(name, 'a' '\\400' ORDER BY id) AS names FROM objects",
  "SELECT STRING_AGG(name, 'a' || 'b' ORDER BY id) AS names FROM objects",
].map((tail, index) => ({name: 'aggregate-property-order-refuse-' + index,
  format: 'aql-text', text: data + tail, parameterDeclarations, parameters}));
export const aggregatePropertyOrderExecutionFailures = [{
  name: 'aggregate-property-order-demanded-argument-failure', format: 'aql-text',
  text: data + "SELECT STRING_AGG(IF(id / (id - id) = 0, name, name), '|' ORDER BY payload.score, id) AS names FROM objects",
  parameterDeclarations, parameters, sourceReadSessionCount: 1, resultNames: ['main'],
}];
aggregatePropertyOrderSuccesses.push(...aggregateOrderParameterSuccesses);
aggregatePropertyOrderRefusals.push(...aggregateOrderParameterRefusals);


// Grouped delimiter literals retain decoded bytes and existing aggregate order.
aggregatePropertyOrderSuccesses.push(
  success('grouped-delimiter-sql', "SELECT STRING_AGG(name, (('' /* separator */ '|')) ORDER BY payload.score NULLS LAST, id) AS names FROM objects"),
  success('grouped-delimiter-pipe-raw', "FROM objects |> AGGREGATE STRING_AGG(name, ((r'\\n' '\\r')) ORDER BY payload.score NULLS LAST, id) AS names", {
    expected: [{names: 'b\\n\rb\\n\ra\\n\rc'}],
  }),
  success('grouped-delimiter-empty', "SELECT STRING_AGG(name, ('|') ORDER BY payload.score NULLS LAST, id) AS names FROM objects", {
    sourceRows: [], expected: [{names: null}],
  }),
);
for (const [kind, value] of [
  ['number', '((1))'], ['parameter', '((@p1))'],
  ['null', '((NULL))'], ['computed', "(('a' || 'b'))"],
]) {
  aggregatePropertyOrderRefusals.push({name: 'aggregate-property-order-refuse-grouped-delimiter-' + kind,
    format: 'aql-text', text: data + 'SELECT STRING_AGG(name, ' + value
      + ' ORDER BY payload.score NULLS LAST, id) AS names FROM objects',
    parameterDeclarations, parameters, expectedCode: 'ClientProgramInvalidInput'});
}
