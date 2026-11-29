import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {structuralToJson, jsonAdmissionDiagnostic} from
  '../_build/js/debug/build/aql_text_test_bridge/aql_text_test_bridge.js';
import {reachSelectorChainSource, type ReachSelectorChainProgram} from './reach-selector-capacity-fixture.mjs';
const fixture = (name: string) => readFileSync(new URL(
  `../spec/frontend/fixtures/sga-surface/${name}`, import.meta.url), 'utf8');
function programSteps(json: string): unknown[] {
  const program: {stages: {steps: unknown[]}[]} = JSON.parse(json);
  return program.stages[0].steps;
}

test('existing Graph OP source preserves shared producers and explicit Results', () => {
  const expected = fixture('reach-subgraph.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(fixture('reach-subgraph.op.aql'))),
    JSON.parse(expected));
});

test('named Graph calls retain the independently authored Program', () => {
  const expected = JSON.parse(fixture('reach-subgraph.expected-program.json'));
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('reach-subgraph.named.aql'))), expected);
});

test('Reach Relation selector resolves bare, quoted and DATA producers', () => {
  const source = fixture('reach-selector.named.aql');
  const expected = JSON.parse(fixture('reach-selector.expected-program.json'));
  assert.equal(jsonAdmissionDiagnostic(JSON.stringify(expected)), '');
  for (const text of [
    source,
    fixture('reach-selector.op.aql'),
    source.replace('from: seeds', 'from: nodes'),
    source.replace('DATA seeds = FROM nodes;',
      'DATA `seed list` = FROM nodes;').replace('from: seeds',
      'from: `seed list`'),
  ]) {
    assert.deepEqual(JSON.parse(structuralToJson(text)), expected);
  }
});

test('Reach selector rejects missing, forward and JSON-string references', () => {
  const source = fixture('reach-selector.named.aql');
  for (const text of [
    source.replace('from: seeds', 'from: missing'),
    source.replace('DATA seeds = FROM nodes;', '').replace(
      'RESULT answer =', 'DATA seeds = FROM nodes; RESULT answer ='),
    source.replace('from: seeds', 'from: "seeds"'),
  ]) {
    assert.equal(structuralToJson(text), '', text);
  }
});

test('Reach selector fixtures preserve duplicate, empty and nullable inputs', () => {
  for (const name of ['reach-selector-duplicates', 'reach-selector-empty',
    'reach-selector-nullable']) {
    const expected = fixture(`${name}.expected-program.json`);
    assert.equal(jsonAdmissionDiagnostic(expected), '', name);
    assert.deepEqual(JSON.parse(structuralToJson(fixture(`${name}.named.aql`))),
      JSON.parse(expected), name);
  }
});

test('Reach capacity sources preserve independently declared chain Programs', () => {
  const source = fixture('reach-selector.named.aql');
  for (const count of [44, 45]) {
    const expected: ReachSelectorChainProgram = JSON.parse(fixture(
      'reach-selector.expected-program.json'));
    const steps = expected.stages[0].steps;
    const nodes = [];
    const edges = [];
    for (let node = count - 1; node >= 0; node--) {
      nodes.push({id: `N${String(node).padStart(2, '0')}`});
    }
    for (let edge = 0; edge < count - 1; edge++) {
      edges.push({src: `N${String(edge).padStart(2, '0')}`,
        dst: `N${String(edge + 1).padStart(2, '0')}`});
    }
    steps[0].values.rows = nodes;
    steps[1].values.rows = edges;
    steps[3].reach.max_depth = count - 1;
    assert.deepEqual(JSON.parse(structuralToJson(
      reachSelectorChainSource(source, count))), expected);
    assert.deepEqual(JSON.parse(reachSelectorChainSource(
      fixture('reach-selector.expected-program.json'), count)), expected);
    assert.equal(jsonAdmissionDiagnostic(JSON.stringify(expected)), '');
  }
});

test('components call and Relation SELECT preserve the authored Result', () => {
  const expected = fixture('components.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(fixture('components.named.aql'))),
    JSON.parse(expected));
});

test('Graph diff and apply retain base and Delta producer references', () => {
  const expected = fixture('diff-apply.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(fixture('diff-apply.named.aql'))),
    JSON.parse(expected));
});

test('mean_graphs retains explicit sample order and repeated producers', () => {
  const expected = fixture('mean-graphs.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(fixture('mean-graphs.named.aql'))),
    JSON.parse(expected));
});

test('graphs_equal reuses one Graph producer without adding a sort', () => {
  const expected = fixture('graphs-equal.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('graphs-equal.named.aql'))), JSON.parse(expected));
});

test('normalized Graph rows retain the authored sort and Result order', () => {
  const expected = fixture('normalize-rows.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('normalize-rows.named.aql'))), JSON.parse(expected));
});

test('degree rows retain Graph input and explicit node ordering', () => {
  const expected = fixture('degree-rows.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('degree-rows.named.aql'))), JSON.parse(expected));
});

test('graph_bounds retains two named Results without inventing an order', () => {
  const expected = fixture('graph-bounds.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('graph-bounds.named.aql'))), JSON.parse(expected));
});

test('traverse paths retain a Relation seed and semantic edge identities', () => {
  const expected = fixture('traverse-paths.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('traverse-paths.named.aql'))), JSON.parse(expected));
});

test('shortest path retains explicit endpoints and the authored hop bound', () => {
  const expected = fixture('shortest-path.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('shortest-path.named.aql'))), JSON.parse(expected));
});

test('structural Graph union preserves both producers and Results', () => {
  const expected = fixture('union-graphs.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('union-graphs.named.aql'))), JSON.parse(expected));
});

test('Graph graft retains the second producer and both Results', () => {
  const expected = fixture('graft-graphs.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('graft-graphs.named.aql'))), JSON.parse(expected));
});

test('Graph subtraction retains operands and endpoint-closed Results', () => {
  const expected = fixture('subtract-graphs.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('subtract-graphs.named.aql'))), JSON.parse(expected));
});

test('Graph match projections retain duplicate selectors and both Results', () => {
  const expected = fixture('match-projections.expected-program.json');
  assert.equal(jsonAdmissionDiagnostic(expected), '');
  assert.deepEqual(JSON.parse(structuralToJson(
    fixture('match-projections.named.aql'))), JSON.parse(expected));
});

const envelope = (body: string) => `AQL '0.1'; PROGRAM 'roles' { STAGE s {
  INPUT g = {"carrier":"graph"}; INPUT target = {"carrier":"graph"};
  DATA output = ${body}; RESULT r = {"from":"output"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;

test('reference names and literal values retain different argument roles', () => {
  const reached = programSteps(structuralToJson(envelope(
    'FROM g |> reach(start: "target", direction: "out", max_depth: 2)')));
  assert.deepEqual(reached,
    [{from: 'g', reach: {start: 'target', direction: 'out', max_depth: 2},
      as: 'output'}]);
  const diff = programSteps(structuralToJson(envelope(
    'FROM g |> graph_diff(with: target)')));
  assert.deepEqual(diff,
    [{from: 'g', graph_diff: {with: 'target'}, as: 'output'}]);
  assert.equal(structuralToJson(envelope('FROM g |> graph_diff(with: "target")')), '');
});

test('Graph composition, Delta and explicit graph lists keep producer edges', () => {
  const body = `AQL '0.1'; PROGRAM 'roles' { STAGE s {
    INPUT g = {"carrier":"graph"}; INPUT target = {"carrier":"graph"};
    DATA groups = FROM g |> components(kind: "weak");
    DATA changes = FROM g |> graph_diff(with: target);
    DATA restored = FROM g |> apply_graph_delta(with: changes, field: "delta");
    DATA average = mean_graphs(with: [g, target, g], weights: [1, 2, 1],
      support: {nodes: 0.5, edges: 0.5},
      properties: {nodes: {}, edges: {}});
    DATA rows = FROM average |> node_rows();
    RESULT r = {"from":"rows"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;
  const lowered = structuralToJson(body);
  assert.notEqual(lowered, '', 'named composition source should be admitted');
  assert.deepEqual(programSteps(lowered), [
    {from: 'g', components: {kind: 'weak'}, as: 'groups'},
    {from: 'g', graph_diff: {with: 'target'}, as: 'changes'},
    {from: 'g', apply_graph_delta: {with: 'changes', field: 'delta'},
      as: 'restored'},
    {mean_graphs: {with: ['g', 'target', 'g'], weights: [1, 2, 1],
      support: {nodes: 0.5, edges: 0.5},
      properties: {nodes: {}, edges: {}}}, as: 'average'},
    {from: 'average', node_rows: true, as: 'rows'},
  ]);
});

test('closed named SGA vocabulary lowers to existing operation bodies', () => {
  const cases: [string, Record<string, unknown>][] = [
    ['reach(start: "A", direction: "out", max_depth: 2)',
      {reach: {start: 'A', direction: 'out', max_depth: 2}}],
    ['traverse(start: {from: target, id: "id"}, direction: "out", max_hops: 2)',
      {traverse: {start: {from: 'target', id: 'id'},
        direction: 'out', max_hops: 2}}],
    ['shortest_path(source: {from: target, id: "id"}, target: {from: g, id: "id"}, max_hops: 2)',
      {shortest_path: {source: {from: 'target', id: 'id'},
        target: {from: 'g', id: 'id'}, max_hops: 2}}],
    ['components(kind: "weak")', {components: {kind: 'weak'}}],
    ['degree(direction: "both")', {degree: {direction: 'both'}}],
    ['graph_bounds(max_nodes: 3)', {graph_bounds: {max_nodes: 3}}],
    ['match_nodes(fields: ["id"])', {match_nodes: {fields: ['id']}}],
    ['match_edges(fields: ["src"])', {match_edges: {fields: ['src']}}],
    ['normalize_graph()', {normalize_graph: true}],
    ['subgraph(nodes: {from: target, id: "id"})',
      {subgraph: {nodes: {from: 'target', id: 'id'}}}],
    ['graft_graph(with: target)', {graft_graph: {with: 'target'}}],
    ['union_graphs(with: [target, g])',
      {union_graphs: {with: ['target', 'g']}}],
    ['subtract_graphs(with: target)', {subtract_graphs: {with: 'target'}}],
    ['graphs_equal(with: target)', {graphs_equal: {with: 'target'}}],
    ['graph_diff(with: target)', {graph_diff: {with: 'target'}}],
    ['apply_graph_delta(with: target, field: "delta")',
      {apply_graph_delta: {with: 'target', field: 'delta'}}],
    ['node_rows()', {node_rows: true}],
    ['edge_rows()', {edge_rows: true}],
  ];
  for (const [call, operation] of cases) {
    const program = structuralToJson(envelope(`FROM g |> ${call}`));
    assert.notEqual(program, '', call);
    assert.deepEqual(programSteps(program),
      [{...operation, from: 'g', as: 'output'}], call);
  }
  const mean = structuralToJson(envelope(
    'mean_graphs(with: [g, target], weights: [1, 1], ' +
    'support: {nodes: 0.5, edges: 0.5}, ' +
    'properties: {nodes: {}, edges: {}})'));
  assert.notEqual(mean, '');
  assert.deepEqual(programSteps(mean), [{
    mean_graphs: {with: ['g', 'target'], weights: [1, 1],
      support: {nodes: 0.5, edges: 0.5},
      properties: {nodes: {}, edges: {}}}, as: 'output',
  }]);
});

test('quoted producer spelling is resolved only at reference positions', () => {
  const source = `AQL '0.1'; PROGRAM 'quoted' { STAGE s {
    INPUT g = {"carrier":"graph"}; INPUT \`peer graph\` = {"carrier":"graph"};
    DATA changes = FROM g |> graph_diff(with: \`peer graph\`);
    RESULT r = {"from":"changes"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;
  assert.deepEqual(programSteps(structuralToJson(source)),
    [{from: 'g', graph_diff: {with: 'peer graph'}, as: 'changes'}]);
});

test('quoted DATA aliases reuse one logical Graph producer', () => {
  const source = `AQL '0.1'; PROGRAM 'shared-graph' { STAGE s {
    INPUT g = {"carrier":"graph"};
    DATA \`peer graph\` = FROM g;
    DATA same = FROM \`peer graph\` |>
      graphs_equal(with: \`peer graph\`);
    RESULT r = {"from":"same"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;
  const expected = {
    version: 'actql/0.1', id: 'shared-graph', stages: [{id: 's',
      inputs: {g: {carrier: 'graph'}},
      steps: [{from: 'g', graphs_equal: {with: 'g'}, as: 'same'}],
      results: {r: {from: 'same'}}}],
    results: {r: {from: {stage: 's', result: 'r'}}},
  };
  assert.deepEqual(JSON.parse(structuralToJson(source)), expected);
});

test('a quoted producer name stays literal in value and field positions', () => {
  const source = `AQL '0.1'; PROGRAM 'roles' { STAGE s {
    INPUT g = {"carrier":"graph"};
    DATA \`peer graph\` = FROM g;
    DATA reached = FROM g |>
      reach(start: "peer graph", direction: "out", max_depth: 1);
    DATA restored = FROM g |>
      apply_graph_delta(with: \`peer graph\`, field: "peer graph");
    RESULT r = {"from":"restored"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;
  assert.deepEqual(programSteps(structuralToJson(source)), [
    {from: 'g', reach: {start: 'peer graph', direction: 'out',
      max_depth: 1}, as: 'reached'},
    {from: 'g', apply_graph_delta: {with: 'g', field: 'peer graph'},
      as: 'restored'},
  ]);
});

test('DATA scope rejects forward and duplicate Graph producers', () => {
  const source = (declarations: string) => `AQL '0.1'; PROGRAM 'scope' { STAGE s {
    INPUT g = {"carrier":"graph"};
    ${declarations}
    RESULT r = {"from":"output"};
  } RESULT r = {"from":{"stage":"s","result":"r"}}; }`;
  for (const declarations of [
    'DATA output = FROM later; DATA later = FROM g;',
    'DATA output = FROM g; DATA output = FROM g;',
    'DATA output = FROM g; DATA g = FROM output;',
    'DATA output = FROM later; DATA later = FROM output;',
  ]) {
    assert.equal(structuralToJson(source(declarations)), '', declarations);
  }
});

test('mean_graphs never adds a Pipe current Graph to its explicit list', () => {
  const namedArgs = 'with: [target], weights: [1], ' +
    'support: {nodes: 0.5, edges: 0.5}, ' +
    'properties: {nodes: {}, edges: {}}';
  assert.equal(structuralToJson(envelope(
    `FROM g |> mean_graphs(${namedArgs})`)), '');
  const generated = programSteps(structuralToJson(envelope(
    `mean_graphs(${namedArgs})`)));
  assert.deepEqual(generated, [{
    mean_graphs: {with: ['target'], weights: [1],
      support: {nodes: 0.5, edges: 0.5},
      properties: {nodes: {}, edges: {}}}, as: 'output',
  }]);
});

test('named Graph arguments reject duplicates and incomplete syntax', () => {
  for (const source of [
    'FROM g |> reach(start: "A", start: "B", direction: "out", max_depth: 2)',
    'FROM g |> graph_diff(with: target,)',
    'FROM g |> graph_diff(with: [target,])',
    'FROM g |> graph_diff(with: missing)',
    'FROM g |> reach(start: target, direction: "out", max_depth: 2)',
    'FROM g |> graph_diff(from: target, with: target)',
    'FROM g |> node_rows(,)',
    'FROM g |> unknown_graph(with: target)',
  ]) {
    assert.equal(structuralToJson(envelope(source)), '', source);
  }
});
