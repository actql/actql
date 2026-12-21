import {graphGraftProgram} from './graph-graft-source-input.mjs';

// Only authored declarations are reused. No Graft, Mean, compiler, or Host
// result supplies an expected value or determines the output schema.
const original = structuredClone(graphGraftProgram);
const [stage] = original.stages;
const [nodes, edges, graph, , ...steps] = stage.steps;
const properties = {nodes: {p: {mean: {missing: 'exclude', nulls: 'exclude'}}},
  edges: {w: {mean: {missing: 'exclude', nulls: 'exclude'}}}};
const mean = {mean_graphs: {with: ['g', 'g', 'g'], weights: [1, 2, 0],
  support: {nodes: 1, edges: 1}, properties}, as: 'combined'};
export const graphMeanProgram = {...original, id: 'fixture.graph_mean', stages: [
  {...stage, steps: [nodes, edges, graph, mean, ...steps] as const},
] as const};
const number = {type: 'number', nullable: false};
const nullableNumber = {...number, nullable: true};
const labels = {type: 'array', nullable: false,
  items: {type: 'string', nullable: false}};
const results = {
  nodes: {rows: [{p: 7, part: 7, node_key: 1, labels: ['Person']}],
    columns: [{name: 'p', contract: nullableNumber},
      ...['part', 'node_key'].map(name => ({name, contract: number})),
      {name: 'labels', contract: labels}]},
  edges: {rows: [{w: 2, part: 7, edge_key: 10, labels: ['R']},
    {w: 5, part: 7, edge_key: 11, labels: ['R']}],
    columns: [{name: 'w', contract: nullableNumber},
      ...['part', 'edge_key'].map(name => ({name, contract: number})),
      {name: 'labels', contract: labels}]},
};
const prefix = 'WITH n AS (SELECT 7 AS part, 1 AS node_key, 7 AS p) ' +
  ', e AS (SELECT 7 AS part, 11 AS edge_key, 1 AS src_key, 1 AS dst_key, 5 AS w ' +
  'UNION ALL SELECT 7 AS part, 10 AS edge_key, 1 AS src_key, 1 AS dst_key, 2 AS w) ' +
  ', g AS (GRAPH (NODE TABLES (n AS N KEY (part, node_key) LABEL Person PROPERTIES (p)) ' +
  'EDGE TABLES (e AS E KEY (part, edge_key) SOURCE KEY (part, src_key) REFERENCES N ' +
  'DESTINATION KEY (part, dst_key) REFERENCES N LABEL R PROPERTIES (w)))) ';
const call = 'mean_graphs(with: [g, g, g], weights: [1, 2, 0], ' +
  "support: {nodes: 1, edges: 1}, properties: {nodes: {p: {mean: {missing: 'exclude', nulls: 'exclude'}}}, " +
  "edges: {w: {mean: {missing: 'exclude', nulls: 'exclude'}}}})";
const empty = structuredClone(graphMeanProgram);
empty.id = 'fixture.graph_mean_empty';
empty.stages[0].steps[0].values.rows = [];
empty.stages[0].steps[1].values.rows = [];

// Distinguishable samples share one admitted definition domain. The declared
// number_sum union doubles complete properties, not keys or edge identities.
// These expectations are arithmetic on authored inputs, never a union result.
const inherited = structuredClone(graphMeanProgram);
const [base] = inherited.stages;
const [sampleNodes, sampleEdges, sampleGraph, sampleMean, ...sampleSteps] = base.steps;
sampleMean.mean_graphs.with = ['doubled', 'g', 'doubled'];
const asymmetric = {...inherited, id: 'fixture.graph_mean_asymmetric', stages: [
  {...base, steps: [sampleNodes, sampleEdges, sampleGraph, {from: 'g',
    union_graphs: {with: ['g'], merge: {node_properties: {p: 'number_sum'},
      edge_properties: {w: 'number_sum'}}}, as: 'doubled'}, sampleMean, ...sampleSteps]},
]};
const asymmetricResults = {
  nodes: {...results.nodes, rows: [{p: 28 / 3, part: 7, node_key: 1, labels: ['Person']}]},
  edges: {...results.edges, rows: [{w: 8 / 3, part: 7, edge_key: 10, labels: ['R']},
    {w: 20 / 3, part: 7, edge_key: 11, labels: ['R']}]},
};

// Independently authored public acceptance controls. Registration is not an
// execution receipt; the delivery record reports which boundaries were run.
export const graphMeanSourceOracles = [
  {name: 'graph-mean-json-explicit-repeated-samples-two-consumers', format: 'json',
    text: JSON.stringify(graphMeanProgram), results, sourceReadCount: 0},
  {name: 'graph-mean-json-empty-graphs', format: 'json', text: JSON.stringify(empty),
    results: {nodes: {...results.nodes, rows: []}, edges: {...results.edges, rows: []}}, sourceReadCount: 0},
  ...(['nodes', 'edges'] as const).map(kind => ({name: 'graph-mean-aql-generator-' + kind,
    format: 'aql-text' as const, text: prefix + ', combined AS (' + call + ') ' +
      (kind === 'nodes'
        ? 'FROM combined |> node_rows() |> SELECT p, part, node_key, labels |> RESULT nodes'
        : 'FROM combined |> edge_rows() |> WHERE w > 0 |> SELECT w, part, edge_key, labels |> ORDER BY edge_key |> RESULT edges'),
    results: kind === 'nodes' ? {nodes: results.nodes} : {edges: results.edges}, sourceReadCount: 0})),
  {name: 'graph-mean-json-asymmetric-ordered-samples', format: 'json',
    text: JSON.stringify(asymmetric), results: asymmetricResults, sourceReadCount: 0},
  {name: 'graph-mean-aql-asymmetric-ordered-samples', format: 'aql-text',
    text: prefix + ", doubled AS (FROM g |> union_graphs(with: [g], " +
      "merge: {node_properties: {p: 'number_sum'}, edge_properties: {w: 'number_sum'}})) " +
      ', combined AS (' + call.replace('[g, g, g]', '[doubled, g, doubled]') + ') ' +
      'FROM combined |> edge_rows() |> SELECT w, part, edge_key, labels |> ORDER BY edge_key |> RESULT edges',
    results: {edges: asymmetricResults.edges}, sourceReadCount: 0},
] as const;

export function graphMeanSourcePartition(partition: string | undefined) {
  return partition === 'basic' ? graphMeanSourceOracles.slice(0, 4) : graphMeanSourceOracles.slice(4);
}

export const graphMeanSourceRefusalOracles = [
  prefix + ', combined AS (FROM g |> ' + call + ') FROM combined |> node_rows() |> SELECT node_key',
  prefix + ', combined AS (' + call.replace('[1, 2, 0]', '[0, 0, 0]') + ') FROM combined |> node_rows() |> SELECT node_key',
  prefix + ', combined AS (' + call.replace('[g, g, g]', '[g, missing, g]') + ') FROM combined |> node_rows() |> SELECT node_key',
];

export const graphMeanSourceRefusals = graphMeanSourceRefusalOracles.map((text, index) => ({
  name: ['graph-mean-refuse-implicit-input', 'graph-mean-refuse-zero-weights',
    'graph-mean-refuse-unknown-sample'][index], format: 'aql-text', text,
}));
