import type {PublicQuerySuccess} from './public-query-input.mjs';

// Reuse independently authored constructor/row contracts, never a product
// compiler or evaluator. Expected values follow the existing subtraction law.
import {graphUnionProgram} from './graph-union-source-input.mjs';
const number = {type: 'number', nullable: false};
const nullableNumber = {type: 'number', nullable: true};
const labels = {type: 'array', nullable: false, items: {type: 'string', nullable: false}};
const nodeColumns = (nullable: boolean) => ['p', 'part', 'node_key'].map(name => ({name,
  contract: name === 'p' && nullable ? nullableNumber : number})).concat([{name: 'labels', contract: labels}]);
const edgeColumns = ['w', 'part', 'edge_key'].map(name => ({name, contract: number}))
  .concat([{name: 'labels', contract: labels}]);
type ResultKind = 'nodes' | 'edges';
type ResultRows = readonly (ReturnType<typeof node> | ReturnType<typeof edges>[number])[];
const result = (kind: ResultKind, rows: ResultRows, nullable = false) => ({[kind]: {rows,
  columns: kind === 'nodes' ? nodeColumns(nullable) : edgeColumns}});
const node = (p: number) => ({p, part: 7, node_key: 1, labels: ['Person']});
const edges = (a: number, b: number) => [{w: a, part: 7, edge_key: 10, labels: ['R']},
  {w: b, part: 7, edge_key: 11, labels: ['R']}];
const merge = {node_properties: {p: 'number_sum'}, edge_properties: {w: 'number_sum'}};
const original = structuredClone(graphUnionProgram);
const [stage] = original.stages;
const [nodes, nodeEdges, graph, , ...steps] = stage.steps;
export const graphSubtractionProgram = {...original, id: 'fixture.graph_subtraction', stages: [
  {...stage, steps: [nodes, nodeEdges, graph,
    {from: 'g', subtract_graphs: {with: 'g', merge}, as: 'combined'}, ...steps] as const},
] as const};

const prefix = 'WITH n AS (SELECT 7 AS part, 1 AS node_key, 7 AS p) ' +
  ', e AS (SELECT 7 AS part, 11 AS edge_key, 1 AS src_key, 1 AS dst_key, 5 AS w ' +
  'UNION ALL SELECT 7 AS part, 10 AS edge_key, 1 AS src_key, 1 AS dst_key, 2 AS w) ' +
  ', g AS (GRAPH (NODE TABLES (n AS N KEY (part, node_key) LABEL Person PROPERTIES (p)) ' +
  'EDGE TABLES (e AS E KEY (part, edge_key) SOURCE KEY (part, src_key) REFERENCES N ' +
  'DESTINATION KEY (part, dst_key) REFERENCES N LABEL R PROPERTIES (w)))) ';
const nullablePrefix = prefix.replace('7 AS p)', 'CAST(NULL AS FLOAT64) AS p)');
const output = (kind: ResultKind) => kind === 'nodes'
  ? ' |> node_rows() |> SELECT p, part, node_key, labels |> ORDER BY node_key |> RESULT nodes'
  : ' |> edge_rows() |> SELECT w, part, edge_key, labels |> ORDER BY edge_key |> RESULT edges';
const textCase = (name: string, call: string, kind: ResultKind, rows: ResultRows,
  extra: Partial<PublicQuerySuccess> & {results?: ReturnType<typeof result>} = {}) => ({
  name: 'graph-subtraction-' + name + '-' + kind, format: 'aql-text',
  text: prefix + 'FROM g |> ' + call + output(kind), results: result(kind, rows),
  sourceReadCount: 0, ...extra});

// Node 1 is removed, node 2 and its self-loop remain; the 1->2 edge must be
// removed by endpoint closure even though it was absent in the peer subgraph.
const subsetPrefix = prefix.replace('1 AS node_key, 7 AS p)',
  '1 AS node_key, 7 AS p UNION ALL SELECT 7 AS part, 2 AS node_key, 9 AS p)')
  .replace('1 AS dst_key, 5 AS w', '2 AS dst_key, 5 AS w')
  .replace('1 AS src_key, 1 AS dst_key, 2 AS w', '2 AS src_key, 2 AS dst_key, 2 AS w');
const peerSelection = ', selected AS (FROM g |> node_rows() |> WHERE node_key = 1 |> SELECT id) ' +
  ', peer AS (FROM g |> subgraph(nodes: {from: selected, id: `id`})) ';
const subsetOriginal = structuredClone(graphSubtractionProgram);
const [subset] = subsetOriginal.stages;
const [subsetNodes, subsetEdges, subsetGraph, , ...subsetSteps] = subset.steps;
subsetNodes.values.rows.push({part: 7, node_key: 2, p: 9});
subsetEdges.values.rows[0].dst_key = 2;
subsetEdges.values.rows[1].src_key = 2;
subsetEdges.values.rows[1].dst_key = 2;
export const graphSubtractionSubsetProgram = {...subsetOriginal, id: 'fixture.graph_subtraction_subset', stages: [
  {...subset, steps: [subsetNodes, subsetEdges, subsetGraph,
    {from: 'g', node_rows: true, as: 'identities'},
    {from: 'identities', filter: {eq: [{field: 'node_key'}, {literal: 1}]}},
    {select: ['id'], as: 'selected'},
    {from: 'g', subgraph: {nodes: {from: 'selected', id: 'id'}}, as: 'peer'},
    {from: 'g', subtract_graphs: {with: 'peer'}, as: 'combined'}, ...subsetSteps] as const},
] as const};
const subsetRows = {nodes: [{p: 9, part: 7, node_key: 2, labels: ['Person']}],
  edges: [{w: 2, part: 7, edge_key: 10, labels: ['R']}]};

export const graphSubtractionSourceSuccesses = [
  {name: 'graph-subtraction-independent-json', format: 'json', text: JSON.stringify(graphSubtractionProgram),
    results: {...result('nodes', [node(14)]), ...result('edges', edges(4, 10))}, sourceReadCount: 0},
  {name: 'graph-subtraction-independent-subset-json', format: 'json', text: JSON.stringify(graphSubtractionSubsetProgram),
    results: {...result('nodes', subsetRows.nodes), ...result('edges', subsetRows.edges)}, sourceReadCount: 0},
  ...(['nodes', 'edges'] as const).map(kind => textCase('uppercase-merge-vocabulary',
    "SUBTRACT_GRAPHS(WITH: g, MERGE: {NODE_PROPERTIES: {p: 'number_sum'}, EDGE_PROPERTIES: {w: 'number_sum'}})",
    kind, kind === 'nodes' ? [node(14)] : edges(4, 10))),
  ...(['nodes', 'edges'] as const).map(kind => textCase('quoted-merge-vocabulary',
    "subtract_graphs(with: g, merge: {`Node_Properties`: {P: 'number_sum'}, `Edge_Properties`: {W: 'number_sum'}})",
    kind, kind === 'nodes' ? [node(14)] : edges(4, 10))),
  ...(['nodes', 'edges'] as const).map(kind => textCase('self-default-removal', 'subtract_graphs(with: g)', kind, [])),
  textCase('explicit-equality-retains-node', "subtract_graphs(with: g, merge: {node_properties: {p: 'exact_equal'}})", 'nodes', [node(7)]),
  textCase('node-policy-does-not-retain-edges', "subtract_graphs(with: g, merge: {node_properties: {p: 'exact_equal'}})", 'edges', []),
  textCase('edge-policy-cannot-resurrect-nodes', "subtract_graphs(with: g, merge: {edge_properties: {w: 'exact_equal'}})", 'edges', []),
  ...(['nodes', 'edges'] as const).map(kind => textCase('quoted-data-numeric-policy', '', kind,
    kind === 'nodes' ? [node(14)] : edges(4, 10), {
      text: prefix + ', `peer graph` AS (FROM g) , remaining AS (FROM g |> ' +
        "subtract_graphs(with: `peer graph`, merge: {node_properties: {p: 'number_sum'}, edge_properties: {w: 'number_sum'}})) FROM remaining" + output(kind)})),
  ...(['nodes', 'edges'] as const).map(kind => textCase('nonempty-subset-and-endpoint-closure', '', kind, subsetRows[kind], {
    text: subsetPrefix + peerSelection + 'FROM g |> subtract_graphs(with: peer)' + output(kind)})),
  textCase('zero-is-retained-value', '', 'nodes', [node(0)], {
    text: prefix.replace('7 AS p)', '0 AS p)') + "FROM g |> subtract_graphs(with: g, merge: {node_properties: {p: 'number_sum'}})" + output('nodes')}),
  textCase('nullable-empty-contract', '', 'nodes', [], {
    text: nullablePrefix + 'FROM g |> subtract_graphs(with: g)' + output('nodes'), results: result('nodes', [], true)}),
];

export const graphSubtractionSourceRefusals = [
  ['string-peer', "subtract_graphs(with: 'g')", 'ClientProgramInvalidInput'],
  ['list-peer', 'subtract_graphs(with: [g])', 'ClientProgramInvalidInput'],
  ['empty-peer-list', 'subtract_graphs(with: [])', 'ClientProgramInvalidInput'],
  ['missing-peer', 'subtract_graphs()', 'ClientProgramInvalidInput'],
  ['unknown-peer', 'subtract_graphs(with: missing)', 'ClientProgramRejected'],
  ['relation-peer', 'subtract_graphs(with: n)', 'ClientProgramRejected'],
  ['extra-argument', 'subtract_graphs(with: g, extra: true)', 'ClientProgramInvalidInput'],
  ['lost-graph-scope', 'node_rows() |> subtract_graphs(with: g)', 'ClientProgramInvalidInput'],
].map<{name: string; format: string; text: string; expectedCode?: string}>(([name, call, expectedCode]) => ({name: 'graph-subtraction-' + name, format: 'aql-text',
  text: prefix + 'FROM g |> ' + call + output('nodes'), expectedCode})).concat([
  {name: 'graph-subtraction-forward-peer', format: 'aql-text', expectedCode: 'ClientProgramRejected',
    text: prefix + ', remaining AS (FROM g |> subtract_graphs(with: later)) , later AS (FROM g) FROM remaining' + output('nodes')},
  {name: 'graph-subtraction-unknown-policy', format: 'aql-text',
    text: prefix + "FROM g |> subtract_graphs(with: g, merge: {node_properties: {p: 'unknown'}})" + output('nodes')},
]);
graphSubtractionSourceRefusals.push(...[
  ['duplicate-node-policy', "{node_properties: {}, NODE_PROPERTIES: {}}"],
  ['duplicate-edge-policy', "{edge_properties: {}, `Edge_Properties`: {}}"],
  ['strategy-value-is-not-vocabulary', "{NODE_PROPERTIES: {p: 'NUMBER_SUM'}}"],
].map(([name, policy]) => ({name: 'graph-subtraction-' + name, format: 'aql-text',
  text: prefix + `FROM g |> subtract_graphs(with: g, merge: ${policy})` + output('nodes'),
  expectedCode: 'ClientProgramInvalidInput'})));
export const graphSubtractionSourceExecutionFailures = [
  {name: 'graph-subtraction-null-is-not-zero', format: 'aql-text', text: nullablePrefix +
    "FROM g |> subtract_graphs(with: g, merge: {node_properties: {p: 'number_sum'}})" + output('nodes'),
    resultNames: ['nodes'], sourceReadCount: 0},
  {name: 'graph-subtraction-conflict-needs-policy', format: 'aql-text', text: prefix +
    ", doubled AS (FROM g |> union_graphs(with: g, merge: {node_properties: {p: 'number_sum'}, edge_properties: {w: 'number_sum'}})) FROM doubled |> subtract_graphs(with: g)" + output('edges'),
    resultNames: ['edges'], sourceReadCount: 0},
];
