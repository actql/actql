// Adopted F04 tie, empty, shared-producer and role-completion cases. These inputs and results
// are authored independently; no lowering or runtime output is inspected.
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {nearestCarrierFixtureDirectory, nearestCarrierSourceRows}
  from './nearest-carrier-source-data.mjs';
type SourceRows = typeof nearestCarrierSourceRows;
type BaseProgram = {
  id: string;
  stages: [{steps: [{values: {rows: SourceRows['queries']}},
    {values: {rows: SourceRows['candidates']}}, ...unknown[]]}, ...unknown[]];
};
type SchemaColumn = {name: string; contract: {type: string; nullable: boolean}};
type PairContract = SchemaColumn['contract'] & {
  fields: {candidate_key: {fields: Record<string, {type: string; nullable: boolean}>}};
};
type ExpectedColumns = [SchemaColumn, SchemaColumn, SchemaColumn & {contract: PairContract}];
const json = async <T,>(name: string): Promise<T> =>
  JSON.parse(await readFile(join(nearestCarrierFixtureDirectory, name), 'utf8')) as T;
const base = await json<BaseProgram>('common-minimal.program.json');
const {columns} = await json<{columns: ExpectedColumns}>('expected-schema.json');
const keptRows = await json<readonly unknown[]>('expected-rows.json');
export const nearestRequiredSourceRows = {
  ties: {queries: structuredClone(nearestCarrierSourceRows.queries), candidates: [
    {item_id: 'z', embedding: [1, 0], label: 'tie z'},
    {item_id: 'b', embedding: [1, 0], label: 'tie b'},
    {item_id: 'a', embedding: [1, 0], label: 'tie a'},
  ]},
  empty: {queries: [], candidates: structuredClone(nearestCarrierSourceRows.candidates)},
};
const pair = (candidate: string, rank: number, field = 'item_id') => ({query_key: {request_id: 'q1'},
  candidate_key: {[field]: candidate}, score: 1, rank});
const sharedContract = structuredClone(columns[2].contract);
sharedContract.fields.candidate_key.fields = {request_id: {type: 'string', nullable: false}};
const sharedColumns = [{name: 'neighbor', contract: sharedContract},
  {name: 'rank', contract: {type: 'number', nullable: false}}];
const definitions = [
  {name: 'ties', rows: nearestRequiredSourceRows.ties, expected: [{note: null, label: 'tie a', neighbor: pair('a', 1)},
    {note: null, label: 'tie b', neighbor: pair('b', 2)}], columns, reads: 2},
  {name: 'empty', rows: nearestRequiredSourceRows.empty, expected: [], columns, reads: 2},
  {name: 'shared-producer', rows: structuredClone(nearestCarrierSourceRows),
    expected: [{neighbor: pair('q1', 1, 'request_id'), rank: 1}], columns: sharedColumns, reads: 1},
];
const kept = 'FROM queries AS q |> NEAREST candidates AS c QUERY KEY (q.request_id) VECTOR q.embedding CANDIDATE KEY (c.item_id) VECTOR c.embedding METRIC dot K 2 KEEP (q.note, c.label) AS neighbor';
const shared = 'FROM queries AS q |> NEAREST queries AS c QUERY KEY (q.request_id) VECTOR q.embedding CANDIDATE KEY (c.request_id) VECTOR c.embedding METRIC dot K 1 AS neighbor |> SELECT neighbor, neighbor.rank AS rank';
// docs/spec/query-text.md, NEAREST KEEP source projection, completes only proven unique Relation roles.
const omittedRoles = kept.replace('QUERY KEY (q.request_id) VECTOR q.embedding CANDIDATE KEY (c.item_id) VECTOR c.embedding ', '');
const textFormats = ['sql', 'aql-text'] as const;

const sqlInputs = 'WITH qv AS (FROM queries |> to_vectors(id: request_id, vector: embedding)), cv AS (FROM candidates |> to_vectors(id: item_id, vector: embedding)) ';
function orderedNearest(source: string, format: 'sql' | 'aql-text') {
  // Use the same WITH form as the carrier cases for SQL with two input roles.
  return (format === 'sql' ? sqlInputs : '') + source + ' |> ORDER BY neighbor.rank';
}
function control(definition: typeof definitions[number]) {
  if (definition.name !== 'shared-producer') {
    const program = structuredClone(base);
    program.id += '.' + definition.name;
    program.stages[0].steps[0].values.rows = structuredClone(definition.rows.queries);
    program.stages[0].steps[1].values.rows = structuredClone(definition.rows.candidates);
    return program;
  }
  // One original Values producer occurs in both NEAREST operand roles.
  const query = structuredClone(base.stages[0].steps[0]);
  return {version: 'actql/0.1', id: 'fixture.nearest_same_producer', stages: [{id: 'main', inputs: {},
    steps: [query, {from: 'queries', nearest: {queries: 'queries', query_id: 'request_id',
      query_vector: 'embedding', candidate_id: 'request_id', candidate_vector: 'embedding', metric: 'dot', k: 1}},
    {derive: {neighbor: {object: {query_key: {object: {request_id: {field: 'query_id'}}},
      candidate_key: {object: {request_id: {field: 'candidate_id'}}}, score: {field: 'score'}, rank: {field: 'rank'}}}}},
    {sort: [{field: 'rank', dir: 'asc', nulls: 'first'}]}, {select: ['neighbor', 'rank'], as: 'out'}],
    results: {rows: {from: 'out', fields: ['neighbor', 'rank']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}
const requiredSuccesses = definitions.flatMap(definition => [
  {name: `nearest-required-${definition.name}-json`, format: 'json' as const, text: JSON.stringify(control(definition)),
    results: {answer: {rows: structuredClone(definition.expected), columns: structuredClone(definition.columns), unordered: true}},
    sourceReadCount: 0, sourceReadSessionCount: 0},
  ...textFormats.map(format => ({name: `nearest-required-${definition.name}-${format}`, format,
    text: definition.name === 'shared-producer'
      ? (format === 'sql' ? `SELECT * FROM (${shared}) AS nearest_rows ORDER BY rank` : shared + ' |> ORDER BY rank')
      : orderedNearest(kept, format),
    results: {answer: {rows: structuredClone(definition.expected), columns: structuredClone(definition.columns), unordered: false}},
    sourceReadCount: definition.reads, sourceReadSessionCount: definition.reads})),
]);
export const nearestRequiredSuccesses = [
  ...requiredSuccesses,
  ...textFormats.map(format => ({
    name: `nearest-required-relation-roles-omitted-${format}`, format,
    text: orderedNearest(omittedRoles, format),
    results: {answer: {rows: keptRows, columns, unordered: false}},
    sourceReadCount: 2, sourceReadSessionCount: 2,
  })),
];
const rejected = [
  ['missing-query-vector', kept.replace(' VECTOR q.embedding', '')],
  ['missing-candidate-vector', kept.replace(' VECTOR c.embedding', '')],
  ['nullable-query-key', kept.replace('QUERY KEY (q.request_id)', 'QUERY KEY (q.note)')],
  ['dimension-mismatch', kept.replace('VECTOR q.embedding', 'VECTOR VECTOR_CONCAT(q.embedding,q.embedding)')],
];
const ambiguousQueries = 'WITH ambiguous_queries AS (FROM queries |> SELECT request_id, note, embedding, embedding AS alternate) ';
export const nearestRequiredRefusals = [
  ...rejected.flatMap(([name, text]) => textFormats.map(format => ({
    name: `nearest-required-${name}-${format}`, format,
    text: orderedNearest(text, format), expectedCode: 'ClientProgramInvalidInput',
  }))),
  ...textFormats.map(format => ({
    name: `nearest-required-relation-roles-ambiguous-${format}`, format,
    text: ambiguousQueries + omittedRoles.replace('FROM queries AS q', 'FROM ambiguous_queries AS q')
      + ' |> ORDER BY neighbor.rank',
    expectedCode: 'ClientProgramInvalidInput',
  })),
];
