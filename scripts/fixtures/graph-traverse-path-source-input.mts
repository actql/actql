// Independent definition preimages and path oracles. No compiler, Graph
// implementation, sampled rows or runtime encoder supplies an expectation.
import {createHash} from 'node:crypto';
import type {FixtureRefusal, PublicQuerySuccess} from './public-query-input.mjs';
type GraphPathRow = {edge_ids: ReturnType<typeof identity>[]; node_ids: ReturnType<typeof identity>[];
  hop_count: number; start_id?: ReturnType<typeof identity>; end_id?: ReturnType<typeof identity>};
type GraphNodeRow = {start_id: ReturnType<typeof identity>; node_id: ReturnType<typeof identity>; depth: number};
type Output<Rows> = {rows: Rows[]; columns: NonNullable<PublicQuerySuccess['columns']>; unordered?: boolean};
type TraversalCase = PublicQuerySuccess & {results: {paths?: Output<GraphPathRow>; nodes?: Output<GraphNodeRow>}};
type Hop = {direction: string; edge_types?: string[]; node_where?: {literal: boolean}; edge_where?: {literal: boolean}};
type GraphTraversal = {start: {from: string; id: string}; hops: Hop[]; path_mode: string; emit: string;
  max_output_rows: number};
const canonical = (value: unknown): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
const number = {type: 'number', nullable: false};
const json = {type: 'json', nullable: false};
const array = {type: 'array', nullable: false, items: json};
const fields = ['start_id', 'end_id', 'hop_count', 'node_ids', 'edge_ids'];
const columns = fields.map(name => ({name, contract:
  name === 'hop_count' ? number : name.endsWith('_ids') ? array : json}));
const values = [
  {schema: {node_key: number}, rows: [{node_key: 1}]},
  ...[10, 11].map(edge_key => ({schema: {edge_key: number, src: number, dst: number},
    rows: [{edge_key, src: 1, dst: 1}]})),
];
const mapping = {version: 'actql-graph-constructor/0.1', nodes: [
  {name: 'N', from: 'n', key: ['node_key'], labels: [{name: 'Node',
    properties: {mode: 'no_properties'}}]},
], edges: ['E', 'F'].map((name, index) => ({name, from: ['e', 'f'][index],
  key: ['edge_key'], source: {definition: 'N', key: ['src']},
  target: {definition: 'N', key: ['dst']}, labels: [{name: 'R',
    properties: {mode: 'no_properties'}}]}))};
const definitionMapping = {...mapping,
  nodes: mapping.nodes.map(({from, ...body}, index) => ({...body, input_occurrence: index})),
  edges: mapping.edges.map(({from, ...body}, index) => ({...body, input_occurrence: index + 1})),
};
const witness = {body: {values: {
  schema: {aql_source_free_unit: {type: 'boolean', nullable: false}},
  rows: [{aql_source_free_unit: true}],
}}, dependencies: []};
// FROM-less SELECT: one witness, a derive of the authored literals, then
// the declared projection. These are definitions, not fetched input bytes.
const literalDefinition = (row: Readonly<Record<string, number | undefined>>) => {
  const producer = {body: {derive: Object.fromEntries(Object.values(row)
    .map((value, index) => ['aql_query_expr_' + index, {literal: value}]))},
  dependencies: [witness]};
  return {body: {select: Object.keys(row).map((name, index) =>
    ({[name]: 'aql_query_expr_' + index}))}, dependencies: [producer]};
};
const domain = (producers: readonly object[]) => cid({constructor: definitionMapping,
  producer_definitions: producers, version: 'actql-graph-definition/0.1'});
const sourceDomain = domain(values.map(value => literalDefinition(value.rows[0])));
const jsonDomain = domain(values.map(value => ({body: {values: value}, dependencies: []})));
const identity = (domain: string, definition: string, key: number) =>
  // ARRAY<JSON> also tags each identity cell, not the surrounding SQL array.
  ({$json: {definition, domain, key: [key], key_types: [{kind: 'number'}]}});
const paths = (domain: string, sequences: readonly number[][]) => sequences.map(sequence => ({
  start_id: identity(domain, 'N', 1), end_id: identity(domain, 'N', 1),
  hop_count: sequence.length,
  node_ids: Array.from({length: sequence.length + 1}, () => identity(domain, 'N', 1)),
  edge_ids: sequence.map(index => identity(domain, ['E', 'F'][index], [10, 11][index])),
}));
// Two distinct parallel self-loops. WALK permits four length-two sequences;
// TRAIL permits the two permutations; ACYCLIC permits only the zero-hop path.
const walk = [[0, 0], [0, 1], [1, 0], [1, 1]];
const trail = [[0, 1], [1, 0]];
const source = 'WITH n AS (SELECT 1 AS node_key) ' +
  ', e AS (SELECT 10 AS edge_key, 1 AS src, 1 AS dst) ' +
  ', f AS (SELECT 11 AS edge_key, 1 AS src, 1 AS dst) ' +
  ', g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node NO PROPERTIES) ' +
  'EDGE TABLES (e AS E KEY (edge_key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES, ' +
  'f AS F KEY (edge_key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES))) ';
const seeds = ', seeds AS (FROM g |> node_rows() |> SELECT id AS element) ';
// The union must execute the actual shared boundary, not merely its two
// component corpora. Match returns the same admitted identity to the existing
// Relation selector; neither the match nor traversal changes the Graph domain.
const matchedSeeds = seeds.replace('node_rows()',
  "match_nodes(definition: 'N', bindings: {identity: `id`}, where: {literal: true}, fields: [`id`])");
const call = (mode = 'trail', minimum = 2, maximum = 2) =>
  "traverse(start: {from: seeds, id: `element`}, direction: 'out', min_hops: " + minimum +
  ', max_hops: ' + maximum + ", path_mode: '" + mode + "', emit: 'paths', max_output_rows: 10)";
const tail = ' |> SELECT ' + fields.join(', ') + ' |> RESULT paths';
const results = (domain: string, sequences: readonly number[][]) => ({paths: {columns, rows: paths(domain, sequences),
  // No SQL ORDER BY is invented. Compare the full path Relation as a multiset,
  // preserving both multiplicity and the order of identities within each path.
  unordered: true}});
const control = JSON.stringify({version: 'actql/0.1', id: 'fixture.traverse_paths',
  stages: [{id: 'main', inputs: {}, steps: [
    ...values.map((value, index) => ({values: value, as: ['n', 'e', 'f'][index]})),
    {graph: mapping, as: 'g'},
    {from: 'g', node_rows: true, as: 'nodes'},
    {from: 'nodes', select: [{element: 'id'}], as: 'seeds'},
    {from: 'g', traverse: {start: {from: 'seeds', id: 'element'}, direction: 'out',
      min_hops: 2, max_hops: 2, path_mode: 'trail', emit: 'paths', max_output_rows: 10}, as: 'visited'},
    {from: 'visited', select: fields, as: 'output'},
  ], results: {out: {from: 'output', fields}}}],
  results: {paths: {from: {stage: 'main', result: 'out'}}}});
// The two ordered hops retain separate filters and the authored output guard.
// This control is constructed from the independent machine fixture above.
export const graphTraverseHopProgram: {id: string; stages: {steps: {traverse?: GraphTraversal}[]}[]}
  = JSON.parse(control);
graphTraverseHopProgram.id = 'fixture.traverse_hop_vocabulary';
graphTraverseHopProgram.stages[0].steps[6].traverse = {
  start: {from: 'seeds', id: 'element'},
  hops: [{direction: 'out', edge_types: ['R'], node_where: {literal: true}},
    {direction: 'out', edge_where: {literal: true}}],
  path_mode: 'trail', emit: 'paths', max_output_rows: 10,
};
const uppercaseHops = "TRAVERSE(START: {FROM: seeds, ID: `element`}, " +
  "HOPS: [{DIRECTION: 'out', EDGE_TYPES: ['R'], NODE_WHERE: {literal: true}}, " +
  "{DIRECTION: 'out', EDGE_WHERE: {literal: true}}], " +
  "PATH_MODE: 'trail', EMIT: 'paths', MAX_OUTPUT_ROWS: 10)";
const rangeCases: [mode: string, minimum: number, sequences: number[][]][] = [
  ['walk', 2, walk], ['trail', 2, trail], ['acyclic', 0, [[]]], ['acyclic', 1, []],
];
export const graphTraversePathSuccesses: TraversalCase[] = [
  {name: 'graph-traverse-paths-json-control', format: 'json', text: control,
    results: results(jsonDomain, trail), sourceReadCount: 0},
  {name: 'graph-traverse-paths-named-match-selector', format: 'aql-text',
    text: source + matchedSeeds + 'FROM g |> ' + call() + tail,
    results: results(sourceDomain, trail), sourceReadCount: 0},
  ...rangeCases.map<TraversalCase>(([mode, minimum, sequences]) => ({
      name: 'graph-traverse-paths-' + mode + '-' + minimum, format: 'aql-text',
      text: source + seeds + 'FROM g |> ' + call(mode, minimum) + tail,
      results: results(sourceDomain, sequences), sourceReadCount: 0,
    })),
  {name: 'graph-traverse-paths-quoted-data-reordered-columns', format: 'aql-text',
    text: source + seeds.replace('seeds', '`seed set`') + ', visited AS (FROM g |> ' +
      call().replace('from: seeds', 'from: `seed set`') + ') FROM visited' +
      ' |> WHERE hop_count > 1 |> SELECT edge_ids, node_ids, hop_count |> ORDER BY hop_count |> RESULT paths',
    results: {paths: {columns: [columns[4], columns[3], columns[2]],
      rows: paths(sourceDomain, trail).map(({edge_ids, node_ids, hop_count}) =>
        ({edge_ids, node_ids, hop_count})), unordered: true}}, sourceReadCount: 0},
  {name: 'graph-traverse-paths-empty-selector', format: 'aql-text',
    text: source + seeds.replace('SELECT id AS element', 'WHERE node_key > 1 |> SELECT id AS element') +
      'FROM g |> ' + call() + tail, results: results(sourceDomain, []), sourceReadCount: 0},
  {name: 'graph-traverse-paths-ordered-hops-empty-label-set', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' +
      "traverse(start: {from: seeds, id: `element`}, hops: [{direction: 'out', edge_types: []}], path_mode: 'walk', emit: 'paths')" + tail,
    results: results(sourceDomain, []), sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-json-control', format: 'json',
    text: JSON.stringify(graphTraverseHopProgram), results: results(jsonDomain, trail), sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-uppercase-paths', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' + uppercaseHops + tail,
    results: results(sourceDomain, trail), sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-quoted-paths', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' + uppercaseHops
      .replaceAll('DIRECTION:', '`DiReCtIoN`:').replace('NODE_WHERE:', '`NoDe_WhErE`:') + tail,
    results: results(sourceDomain, trail), sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-uppercase-nodes', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' + uppercaseHops.replace("EMIT: 'paths'", "EMIT: 'nodes'")
      + ' |> SELECT start_id, node_id, depth |> ORDER BY depth |> RESULT nodes',
    results: {nodes: {columns: [
      {name: 'start_id', contract: json}, {name: 'node_id', contract: json}, {name: 'depth', contract: number}],
    rows: [{start_id: identity(sourceDomain, 'N', 1), node_id: identity(sourceDomain, 'N', 1), depth: 2}]}},
    sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-empty-labels', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' + uppercaseHops.replace("EDGE_TYPES: ['R']", 'EDGE_TYPES: []') + tail,
    results: results(sourceDomain, []), sourceReadCount: 0},
  {name: 'graph-traverse-hop-vocabulary-false-predicate', format: 'aql-text',
    text: source + seeds + 'FROM g |> ' + uppercaseHops.replace('EDGE_WHERE: {literal: true}',
      'EDGE_WHERE: {literal: false}') + tail,
    results: results(sourceDomain, []), sourceReadCount: 0},
];
export const graphTraversePathRefusals: FixtureRefusal[] = [
  ['unknown-selector', call().replace('from: seeds', 'from: missing')],
  ['string-selector-reference', call().replace('from: seeds', "from: 'seeds'")],
  ['missing-selector-column', call().replace("id: `element`", "id: `missing`")],
  ['missing-emission', call().replace(", emit: 'paths'", '')],
  ['unknown-emission', call().replace("emit: 'paths'", "emit: 'invented'")],
  ['parameter-emission', call().replace("emit: 'paths'", 'emit: @emission')],
  ['invalid-hop-bound', call().replace('max_hops: 2', 'max_hops: 1')],
  ['invalid-path-mode', call().replace("'trail'", "'invented'")],
  ['extra-argument', call().replace('max_output_rows: 10', 'max_output_rows: 10, extra: true')],
].map<FixtureRefusal>(([name, operation]) => ({name: 'graph-traverse-paths-' + name, format: 'aql-text',
  text: source + seeds + 'FROM g |> ' + operation + tail,
  ...(['missing-emission', 'unknown-emission', 'parameter-emission'].includes(name)
    ? {expectedCode: 'ClientProgramImplementationLimit'} : {})}));
for (const name of ['depth', 'node_id']) graphTraversePathRefusals.push({
  name: 'graph-traverse-paths-node-field-' + name, format: 'aql-text',
  text: source + seeds + 'FROM g |> ' + call() + ' |> SELECT ' + name + ' |> RESULT paths',
});
graphTraversePathRefusals.push(...[
  ['matched-missing-selector-column', call().replace("id: `element`", "id: `missing`") + tail],
  ['matched-node-only-output', call() + ' |> SELECT depth |> RESULT paths'],
].map<FixtureRefusal>(([name, suffix]) => ({name: 'graph-traverse-paths-' + name,
  format: 'aql-text', text: source + matchedSeeds + 'FROM g |> ' + suffix})));
graphTraversePathRefusals.push(...[
  ['duplicate-direction', uppercaseHops.replace("DIRECTION: 'out'", "DIRECTION: 'out', direction: 'in'")],
  ['duplicate-label-filter', uppercaseHops.replace("EDGE_TYPES: ['R']", "EDGE_TYPES: ['R'], edge_types: []")],
  ['direction-value', uppercaseHops.replace("DIRECTION: 'out'", "DIRECTION: 'OUT'")],
  ['unknown-hop-field', uppercaseHops.replace("EDGE_TYPES: ['R']", "EDGE_TYPES: ['R'], EXTRA: true")],
  ['mixed-modes', uppercaseHops.replace('MAX_OUTPUT_ROWS: 10', "MAX_OUTPUT_ROWS: 10, DIRECTION: 'out'")],
].map<FixtureRefusal>(([name, operation]) => ({name: 'graph-traverse-hop-vocabulary-refuse-' + name,
  format: 'aql-text', text: source + seeds + 'FROM g |> ' + operation + tail,
  expectedCode: 'ClientProgramInvalidInput'})));
