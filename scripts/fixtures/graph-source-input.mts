// Independent expectations for the new source route. This app does not
// import the frontend or manufacture a checked Program/Graph at runtime.
const number = (name: string) => ({name, contract: {type: 'number', nullable: false}});
const nodes = "WITH n AS (SELECT 1 AS id, 'Company' AS entity_type), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Person PROPERTIES (id, entity_type)))) ";
// Distinct element definitions keep their own keys. Same-definition parallel
// edges remain a separate obligation, independently of these scoped loops.
const loops = "WITH n AS (SELECT 1 AS id), e AS (SELECT 10 AS key, 1 AS src, 1 AS dst), f AS (SELECT 11 AS key, 1 AS src, 1 AS dst), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES) EDGE TABLES (e AS E KEY (key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES, f AS F KEY (key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES))) ";
const parallel = "WITH n AS (SELECT 1 AS id), e AS (SELECT 10 AS key, 1 AS src, 1 AS dst UNION ALL SELECT 11 AS key, 1 AS src, 1 AS dst), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES) EDGE TABLES (e AS E KEY (key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES))) ";
const nodeGraph = (body: string) => 'WITH n AS (' + body + '), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Node PROPERTIES (id)))) ';
const edgeGraph = (body: string) => 'WITH n AS (SELECT 1 AS id), e AS (' + body +
  '), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES) EDGE TABLES (e AS E KEY (key) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES))) ';
const scopedNodes = (label: string) => "WITH p AS (SELECT 1 AS id, 'Person' AS tag), c AS (SELECT 1 AS id, 'Firmxx' AS tag), g AS (GRAPH (NODE TABLES (p AS P KEY (id) LABEL Node PROPERTIES (id, tag), c AS C KEY (id) LABEL " + label + ' PROPERTIES (tag, id)))) ';
const scopedEndpoint = 'WITH n AS (SELECT 1 AS id), e AS (SELECT 10 AS key, 1 AS src, 1 AS dst), g AS (GRAPH (NODE TABLES (n AS P KEY (id) LABEL Person NO PROPERTIES, n AS C KEY (id) LABEL Company NO PROPERTIES) EDGE TABLES (e AS E KEY (key) SOURCE KEY (src) REFERENCES P DESTINATION KEY (dst) REFERENCES C LABEL R NO PROPERTIES))) ';
const labelSpelling = 'WITH n AS (SELECT 1 AS id), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Primary PROPERTIES (id AS ID) LABEL Secondary PROPERTIES (id AS id)))) ';
const scopedColumns = [number('id'), {name: 'tag', contract: {type: 'string', nullable: false, max_utf8_bytes: 6}}];
// This ordinary JSON control is written directly from the Graph/traverse
// contracts, independently of the text compiler and its physical slot names.
const boundedControl = {
  version: 'actql/0.1', id: 'fixture.bounded_graph_walk',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}]}, as: 'n'},
    {values: {schema: Object.fromEntries(['key', 'src', 'dst'].map(field => [field, {type: 'number', nullable: false}])),
      rows: [{key: 10, src: 1, dst: 1}, {key: 11, src: 1, dst: 1}]}, as: 'e'},
    {graph: {version: 'actql-graph-constructor/0.1',
      nodes: [{name: 'N', from: 'n', key: ['id'], labels: [{name: 'Node', properties: {mode: 'no_properties'}}]}],
      edges: [{name: 'E', from: 'e', key: ['key'],
        source: {definition: 'N', key: ['src'], references_key: ['id']},
        target: {definition: 'N', key: ['dst'], references_key: ['id']},
        labels: [{name: 'R', properties: {mode: 'no_properties'}}]}]}, as: 'g'},
    {from: 'g', match_nodes: {definition: 'N', label: 'Node', where: {literal: true},
      bindings: {identity: 'identity'}, fields: ['identity']}, as: 'seeds'},
    {from: 'g', traverse: {start: {from: 'seeds', id: 'identity'}, direction: 'out',
      min_hops: 2, max_hops: 2, path_mode: 'walk', edge_types: ['R'], emit: 'paths'}, as: 'paths'},
    {from: 'paths', select: [{depth: 'hop_count'}], as: 'depths'},
  ], results: {paths: {from: 'depths', fields: ['depth']}}}],
  results: {paths: {from: {stage: 'main', result: 'paths'}}},
};

// The constructor borrows n twice, once per definition. The other two
// Stage inputs belong to later operations and cannot satisfy either port.
const constructorPortControl = {
  version: 'actql/0.1', id: 'fixture.graph_constructor_ports',
  stages: [
    ...[
      {id: 'keys', rows: [{node_key: 1, value: 7}]},
      {id: 'tags', rows: [{tag: 20}, {tag: 10}]},
      {id: 'reference', rows: [{marker: 42}]},
    ].map(({id, rows}) => ({
      id, inputs: {},
      steps: [{values: {schema: Object.fromEntries(Object.keys(rows[0]).map(field => [field, number(field).contract])),
        rows}, as: 'rows'}],
      results: {out: {from: 'rows', fields: Object.keys(rows[0])}},
    })),
    {id: 'main', inputs: {
      n: {result: {stage: 'keys', result: 'out'}},
      t: {result: {stage: 'tags', result: 'out'}},
      r: {result: {stage: 'reference', result: 'out'}},
    }, steps: [
      {graph: {version: 'actql-graph-constructor/0.1',
        nodes: [{name: 'N', from: 'n', key: ['node_key'],
          labels: [{name: 'Node', properties: {mode: 'no_properties'}}]}],
        edges: [{name: 'E', from: 'n', key: ['node_key'],
          source: {definition: 'N', key: ['node_key']},
          target: {definition: 'N', key: ['node_key']},
          labels: [{name: 'Edge', properties: {mode: 'columns', columns: [{from: 'value', to: 'value'}]}}]}]}, as: 'g'},
      {from: 'g', match_edges: {definition: 'E', fields: ['value']}, as: 'selected'},
      {from: 'selected', cross_join: {with: 't', max_output_rows: 2,
        select: {value: 'left.value', tag: 'right.tag'}}, as: 'tagged'},
      {from: 'tagged', cross_join: {with: 'r', max_output_rows: 2,
        select: {value: 'left.value', tag: 'left.tag', marker: 'right.marker'}}, as: 'marked'},
      {from: 'marked', sort: [{field: 'tag', dir: 'asc', nulls: 'first'}], as: 'sorted'},
    ], results: {out: {from: 'sorted', fields: ['value', 'tag', 'marker']}}},
  ],
  results: {answer: {from: {stage: 'main', result: 'out'}}},
};

export const graphSourceSuccesses = [
  {name: 'data-set-order-reuses-hidden-slot', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id UNION ALL SELECT 1 AS other ORDER BY id + 1, id + 1 DESC LIMIT 1) FROM n |> SELECT id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}], columns: [number('id')]}}, sourceReadCount: 0},
  {name: 'data-quoted-set-order', format: 'aql-text',
    text: 'WITH `n` AS (SELECT 2 AS id UNION ALL SELECT 1 AS other ORDER BY id) FROM `n` |> SELECT id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}, {id: 2}], columns: [number('id')]}}, sourceReadCount: 0},
  {name: 'data-retained-results', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id) FROM n |> RESULT original |> WHERE id > 0 |> RESULT active',
    results: {original: {rows: [{id: 2}], columns: [number('id')]},
      active: {rows: [{id: 2}], columns: [number('id')]}}, sourceReadCount: 0},
  {name: 'keyed-bounded-independent-json', format: 'json', text: JSON.stringify(boundedControl),
    results: {paths: {rows: [{depth: 2}, {depth: 2}, {depth: 2}, {depth: 2}],
      columns: [number('depth')]}}, sourceReadCount: 0},
  {name: 'keyed-constructor-checked-receiving-ports', format: 'json',
    text: JSON.stringify(constructorPortControl),
    results: {answer: {rows: [{value: 7, tag: 10, marker: 42}, {value: 7, tag: 20, marker: 42}],
      columns: [number('value'), number('tag'), number('marker')]}}, sourceReadCount: 0},
  ...([['WALK', 4], ['', 4], ['TRAIL', 2], ['ACYCLIC', 0]] as const).flatMap(([mode, count]) => [
    {name: 'keyed-bounded-two-hop-' + (mode ? mode.toLowerCase() : 'default-walk'), format: 'aql-text',
      text: parallel + 'FROM GRAPH g |> MATCH p = ' + mode +
        ' (:Node)-[:R]->{2,2}(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
      results: {paths: {rows: Array.from({length: count}, () => ({depth: 2})),
        columns: [number('depth')]}}, sourceReadCount: 0},
    {name: 'keyed-bounded-zero-through-two-' + (mode ? mode.toLowerCase() : 'default-walk'), format: 'aql-text',
      text: parallel + 'FROM GRAPH g |> MATCH p = ' + mode +
        ' (:Node)-[:R]->{0,2}(:Node) |> SELECT PATH_LENGTH(p) AS depth |> ORDER BY depth |> RESULT paths',
      results: {paths: {rows: [{depth: 0}, ...(mode === 'ACYCLIC' ? [] : [{depth: 1}, {depth: 1}]),
        ...Array.from({length: count}, () => ({depth: 2}))], columns: [number('depth')]}}, sourceReadCount: 0},
  ]),
  {name: 'keyed-static-label', format: 'aql-text',
    text: nodes + 'FROM GRAPH g |> MATCH WALK (a:Person) |> SELECT a.id AS id, a.entity_type AS category |> RESULT people',
    results: {people: {rows: [{id: 1, category: 'Company'}], columns: [number('id'),
      {name: 'category', contract: {type: 'string', nullable: false, max_utf8_bytes: 7}}]}},
    sourceReadCount: 0},
  {name: 'keyed-normalized-graph-consumer', format: 'aql-text',
    text: nodes + 'FROM GRAPH g |> normalize_graph() |> MATCH WALK (a:Person) |> SELECT a.id AS id |> RESULT people',
    results: {people: {rows: [{id: 1}], columns: [number('id')]}},
    sourceReadCount: 0},
  {name: 'keyed-empty-property-filter', format: 'aql-text',
    text: nodes + "FROM GRAPH g |> MATCH WALK (a:Person WHERE entity_type = 'Person') |> SELECT a.id AS id |> RESULT people",
    results: {people: {rows: [], columns: [number('id')]}}, sourceReadCount: 0},
  {name: 'keyed-default-node-mode', format: 'aql-text',
    text: nodes + 'FROM GRAPH g |> MATCH (a:Person) |> SELECT a.id AS id, a.entity_type AS category |> RESULT people',
    results: {people: {rows: [{id: 1, category: 'Company'}], columns: [number('id'),
      {name: 'category', contract: {type: 'string', nullable: false, max_utf8_bytes: 7}}]}}, sourceReadCount: 0},
  {name: 'keyed-explicit-projection-star', format: 'aql-text',
    text: nodes + 'FROM GRAPH g |> MATCH WALK (`a`:Person) |> SELECT `a`.`ID` AS id |> SELECT * |> RESULT people',
    results: {people: {rows: [{id: 1}], columns: [number('id')]}}, sourceReadCount: 0},
  ...([['WALK', 4], ['', 4], ['TRAIL', 2], ['ACYCLIC', 0]] as const).map(([mode, count]) => ({
    name: 'keyed-scoped-loops-' + (mode ? mode.toLowerCase() : 'default-walk'), format: 'aql-text',
    text: loops + 'FROM GRAPH g |> MATCH p = ' + mode +
      ' (:Node)-[:R]->(:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
    results: {paths: {rows: Array.from({length: count}, () => ({depth: 2})),
      columns: [number('depth')]}}, sourceReadCount: 0,
  })),
  ...([['WALK', 4], ['', 4], ['TRAIL', 2], ['ACYCLIC', 0]] as const).map(([mode, count]) => ({
    name: 'keyed-parallel-one-definition-' + (mode ? mode.toLowerCase() : 'default-walk'), format: 'aql-text',
    text: parallel + 'FROM GRAPH g |> MATCH p = ' + mode +
      ' (:Node)-[:R]->(:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
    results: {paths: {rows: Array.from({length: count}, () => ({depth: 2})),
      columns: [number('depth')]}}, sourceReadCount: 0,
  })),
  {name: 'keyed-composite-node-keys', format: 'aql-text',
    text: 'WITH n AS (SELECT 1 AS part, 23 AS id UNION ALL SELECT 12 AS part, 3 AS id), g AS (GRAPH (NODE TABLES (n AS N KEY (part, id) LABEL Node PROPERTIES (part, id)))) FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.part AS part, a.id AS id |> RESULT nodes',
    results: {nodes: {rows: [{part: 1, id: 23}, {part: 12, id: 3}],
      columns: [number('part'), number('id')], unordered: true}}, sourceReadCount: 0},
  {name: 'keyed-composite-edge-keys', format: 'aql-text',
    text: 'WITH n AS (SELECT 1 AS id), e AS (SELECT 7 AS part, 1 AS seq, 1 AS src, 1 AS dst UNION ALL SELECT 7 AS part, 2 AS seq, 1 AS src, 1 AS dst), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES) EDGE TABLES (e AS E KEY (part, seq) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL R NO PROPERTIES))) FROM GRAPH g |> MATCH p = TRAIL (:Node)-[:R]->(:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
    results: {paths: {rows: [{depth: 2}, {depth: 2}], columns: [number('depth')]}}, sourceReadCount: 0},
  {name: 'keyed-null-node-key-exclusion', format: 'aql-text',
    text: nodeGraph('SELECT 1 AS id UNION ALL SELECT CAST(NULL AS FLOAT64) AS id') +
      'FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.id AS id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}], columns: [{name: 'id', contract: {type: 'number', nullable: true}}]}}, sourceReadCount: 0},
  {name: 'keyed-all-null-key-typed-empty', format: 'aql-text',
    text: nodeGraph('SELECT CAST(NULL AS FLOAT64) AS id') +
      'FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.id AS id |> RESULT nodes',
    results: {nodes: {rows: [], columns: [{name: 'id', contract: {type: 'number', nullable: true}}]}}, sourceReadCount: 0},
  {name: 'keyed-null-key-and-unmatched-endpoint-exclusion', format: 'aql-text',
    text: edgeGraph('SELECT 10 AS key, 1 AS src, 1 AS dst UNION ALL SELECT CAST(NULL AS FLOAT64) AS key, 1 AS src, 1 AS dst UNION ALL SELECT 11 AS key, 2 AS src, 1 AS dst UNION ALL SELECT 12 AS key, CAST(NULL AS FLOAT64) AS src, 1 AS dst') +
      'FROM GRAPH g |> MATCH p = WALK (:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
    results: {paths: {rows: [{depth: 1}], columns: [number('depth')]}}, sourceReadCount: 0},
  {name: 'keyed-static-label-set', format: 'aql-text',
    text: 'WITH n AS (SELECT 1 AS id), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Person PROPERTIES (id) LABEL Account PROPERTIES (id)))) FROM GRAPH g |> MATCH WALK (a:account) |> SELECT a.id AS id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}], columns: [number('id')]}}, sourceReadCount: 0},
  ...[['Node', 'Person'], ['`coMPaNY`', 'Firmxx']].map(([label, tag]) => ({
    name: 'keyed-definition-label-' + tag, format: 'aql-text',
    text: scopedNodes('Company') + 'FROM GRAPH g |> MATCH WALK (a:' + label + ') |> SELECT a.id, a.tag |> RESULT nodes',
    results: {nodes: {rows: [{id: 1, tag}], columns: scopedColumns}}, sourceReadCount: 0,
  })),
  {name: 'keyed-shared-label-definition-multiplicity', format: 'aql-text',
    text: scopedNodes('Node') + 'FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.id, a.tag |> RESULT nodes',
    results: {nodes: {rows: [{id: 1, tag: 'Person'}, {id: 1, tag: 'Firmxx'}],
      columns: scopedColumns, unordered: true}}, sourceReadCount: 0},
  {name: 'keyed-definition-scoped-endpoint', format: 'aql-text',
    text: scopedEndpoint + 'FROM GRAPH g |> MATCH p = ACYCLIC (:Person)-[:R]->() |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths',
    results: {paths: {rows: [{depth: 1}], columns: [number('depth')]}}, sourceReadCount: 0},
  ...[['secondary', '(a:secondary WHERE `Id` = 1)'], ['all-labels', '(a WHERE `Id` = 1)']].map(([name, pattern]) => ({
    name: 'keyed-property-spelling-' + name, format: 'aql-text',
    text: labelSpelling + 'FROM GRAPH g |> MATCH WALK ' + pattern + ' |> SELECT a.id AS id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}], columns: [number('id')]}}, sourceReadCount: 0,
  })),
  {name: 'keyed-property-spelling-definitions', format: 'aql-text',
    text: scopedNodes('Node').replace('PROPERTIES (tag, id)', 'PROPERTIES (id AS ID, tag AS TAG)') +
      'FROM GRAPH g |> MATCH WALK (a:Node WHERE `Id` = 1) |> SELECT a.id, a.tag |> ORDER BY tag |> RESULT nodes',
    results: {nodes: {rows: [{id: 1, tag: 'Firmxx'}, {id: 1, tag: 'Person'}],
      columns: scopedColumns}}, sourceReadCount: 0},
];
export const graphSourceExecutionFailures = [
  {name: 'keyed-duplicate-node-key', format: 'aql-text',
    text: nodeGraph('SELECT 1 AS id UNION ALL SELECT 1 AS id') +
      'FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.id AS id |> RESULT nodes', resultNames: ['nodes'], sourceReadCount: 0},
  {name: 'keyed-duplicate-edge-key', format: 'aql-text',
    text: edgeGraph('SELECT 10 AS key, 1 AS src, 1 AS dst UNION ALL SELECT 10 AS key, 1 AS src, 1 AS dst') +
      'FROM GRAPH g |> MATCH p = WALK (:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths', resultNames: ['paths'], sourceReadCount: 0},
  {name: 'keyed-duplicate-before-endpoint-exclusion', format: 'aql-text',
    text: edgeGraph('SELECT 10 AS key, 1 AS src, 1 AS dst UNION ALL SELECT 10 AS key, 2 AS src, 1 AS dst') +
      'FROM GRAPH g |> MATCH p = WALK (:Node)-[:R]->(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths', resultNames: ['paths'], sourceReadCount: 0},
];
export const graphSourceRefusals = [
  ...['WALK', 'TRAIL', 'ACYCLIC'].flatMap(mode => [
    ['named-edge', '-[e:R]->{1,2}'], ['missing-edge-property', '-[:R WHERE key > 0]->{1,2}'],
    ['reversed-bounds', '-[:R]->{2,1}'], ['zero-upper-bound', '-[:R]->{0,0}'],
  ].map(([name, edge]) => ({name: 'keyed-bounded-invalid-' + mode.toLowerCase() + '-' + name,
    format: 'aql-text', text: parallel + 'FROM GRAPH g |> MATCH p = ' + mode +
      ' (:Node)' + edge + '(:Node) |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths'}))),
  {name: 'keyed-property-spelling-source-collision', format: 'aql-text',
    text: 'WITH n AS (SELECT 1 AS id, 2 AS other), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Primary PROPERTIES (id AS ID) LABEL Secondary PROPERTIES (other AS id)))) FROM GRAPH g |> MATCH WALK (a:secondary) |> SELECT a.id AS id'},
  {name: 'keyed-unadapted-endpoint-label', expectedCode: 'ClientProgramImplementationLimit', format: 'aql-text', text: scopedEndpoint + 'FROM GRAPH g |> MATCH p = ACYCLIC (:Person)-[:R]->(:Person) |> SELECT PATH_LENGTH(p) AS depth'},
  {name: 'keyed-unadapted-heterogeneous-binding', format: 'aql-text',
    text: scopedNodes('Company').replace('LABEL Company PROPERTIES (tag, id)', 'LABEL Company PROPERTIES (id)') +
      'FROM GRAPH g |> MATCH WALK (a) |> SELECT a.tag'},
  {name: 'unsupported-mean-consumer', format: 'aql-text', text: nodes + ', combined AS (mean_graphs(with: [g, g])) FROM GRAPH combined |> MATCH WALK (a:Person) |> SELECT a.id'},
  {name: 'keyed-star', expectedCode: 'ClientProgramImplementationLimit', format: 'aql-text', text: nodes + 'FROM GRAPH g |> MATCH WALK (a) |> SELECT *'},
  {name: 'keyed-implicit-element-export', expectedCode: 'ClientProgramImplementationLimit', format: 'aql-text', text: nodes + 'FROM GRAPH g |> MATCH WALK (a)'},
  {name: 'keyed-missing-binding', format: 'aql-text', text: nodes + 'FROM GRAPH missing |> MATCH WALK (a) |> SELECT a.id'},
  {name: 'keyed-missing-property', format: 'aql-text', text: nodes + 'FROM GRAPH g |> MATCH WALK (a) |> SELECT a.missing'},
  {name: 'keyed-private-slot', format: 'aql-text', text: nodes + 'FROM GRAPH g |> MATCH WALK (a) |> SELECT aql_keyed_identity_2'},
  {name: 'retired-constructor', format: 'aql-text', text: 'WITH g AS (graph(nodes: n)) FROM GRAPH g |> MATCH WALK (a) |> SELECT a.id'},
  {name: 'data-forward-reference', format: 'aql-text', text: 'WITH n AS (FROM later |> SELECT id), later AS (SELECT 1 AS id) FROM n |> SELECT id'},
  {name: 'data-duplicate', format: 'aql-text', text: 'WITH n AS (SELECT 1 AS id), `N` AS (SELECT 2 AS id) FROM n |> SELECT id'},
  {name: 'data-sql-format', format: 'sql', text: 'DATA n = SELECT 1 AS id; FROM n |> SELECT id'},
];
