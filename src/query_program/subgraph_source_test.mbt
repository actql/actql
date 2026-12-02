///|
test "independent common Subgraph control is already checked" {
  let program = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.subgraph","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"node_key":{"type":"number","nullable":false},"p":{"type":"number","nullable":false}},"rows":[{"node_key":1,"p":7}]},"as":"n"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"n","key":["node_key"],"labels":[{"name":"Person","properties":{"mode":"columns","columns":[{"from":"p","to":"p"}]}}]}],"edges":[]},"as":"g"},{"from":"g","node_rows":true,"as":"selected"},{"from":"g","subgraph":{"nodes":{"from":"selected","id":"id"}},"as":"slice"},{"from":"slice","node_rows":true,"as":"rows"}],"results":{"out":{"from":"rows","fields":["node_key","p"]}}}],"results":{"answer":{"from":{"stage":"main","result":"out"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  match
    @check.check_parsed_with_evidence(
      program,
      graph_rows_environment(),
      None,
      [],
      graph_rows_check_limits(),
    ) {
    Checked(_) => ()
    Rejected(diagnostic) => graph_rows_rejected(diagnostic)
    NeedsInputs(_) => fail("The common Subgraph control has no external input")
  }
}

///|
test "Subgraph source preserves its Relation selector in an independent complete Program" {
  let actual = compile_with_set(
    "WITH n AS (SELECT 1 AS node_key, 7 AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Person PROPERTIES (p)))), selected AS (FROM g |> node_rows() |> SELECT id), slice AS (FROM g |> subgraph(nodes: {from: selected, id: `id`})) FROM slice |> node_rows() |> SELECT p, node_key",
  )
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.query_pair","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"aql_source_free_unit":{"type":"boolean","nullable":false}},"rows":[{"aql_source_free_unit":true}]},"as":"aql_script_seed_1"},{"from":"aql_script_seed_1","derive":{"aql_query_expr_0":{"literal":1},"aql_query_expr_1":{"literal":7}}},{"select":[{"node_key":"aql_query_expr_0"},{"p":"aql_query_expr_1"}],"as":"aql_script_cte_0"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"aql_script_cte_0","key":["node_key"],"labels":[{"name":"Person","properties":{"mode":"columns","columns":[{"from":"p","to":"p"}]}}]}],"edges":[]},"as":"aql_with_graph_2"},{"from":"aql_with_graph_2","node_rows":true,"as":"aql_sga_4"},{"from":"aql_sga_4","select":["id"],"as":"aql_script_cte_3"},{"from":"aql_with_graph_2","subgraph":{"nodes":{"from":"aql_script_cte_3","id":"id"}},"as":"aql_sga_5"},{"from":"aql_sga_5","node_rows":true,"as":"aql_sga_6"},{"from":"aql_sga_6","select":["p","node_key"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["p","node_key"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  assert_eq(semantic(actual), semantic(expected))
  match
    @check.check_parsed_with_evidence(
      actual,
      graph_rows_environment(),
      None,
      [],
      graph_rows_check_limits(),
    ) {
    Checked(_) => ()
    Rejected(diagnostic) => graph_rows_rejected(diagnostic)
    NeedsInputs(_) => fail("The selector reuses its emitted producer")
  }
}

///|
test "Subgraph predicate parameters preserve the independent expression Program" {
  let script = @query.parse_query_script(
    "WITH n AS (SELECT 1 AS node_key, 7 AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Person PROPERTIES (p)))), selected AS (FROM g |> node_rows() |> SELECT id), slice AS (FROM g |> subgraph(nodes: {from: selected, id: `id`}, edges: {gt: [@p, {literal: 0}]})) FROM slice |> node_rows() |> SELECT p, node_key",
    syntax_limits(),
  ).unwrap()
  let actual = @query_program.compile_query_script(
    script,
    {
      ..fixture_context(),
      inputs: [],
      parameter_declarations: Some(number_parameter_declarations()),
    },
    construction_limits(),
  ).unwrap()
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.query_pair","params":{"p":{"type":"number"}},"stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"aql_source_free_unit":{"type":"boolean","nullable":false}},"rows":[{"aql_source_free_unit":true}]},"as":"aql_script_seed_1"},{"from":"aql_script_seed_1","derive":{"aql_query_expr_0":{"literal":1},"aql_query_expr_1":{"literal":7}}},{"select":[{"node_key":"aql_query_expr_0"},{"p":"aql_query_expr_1"}],"as":"aql_script_cte_0"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"aql_script_cte_0","key":["node_key"],"labels":[{"name":"Person","properties":{"mode":"columns","columns":[{"from":"p","to":"p"}]}}]}],"edges":[]},"as":"aql_with_graph_2"},{"from":"aql_with_graph_2","node_rows":true,"as":"aql_sga_4"},{"from":"aql_sga_4","select":["id"],"as":"aql_script_cte_3"},{"from":"aql_with_graph_2","subgraph":{"nodes":{"from":"aql_script_cte_3","id":"id"},"edges":{"gt":[{"$param":"p"},{"literal":0}]}},"as":"aql_sga_5"},{"from":"aql_sga_5","node_rows":true,"as":"aql_sga_6"},{"from":"aql_sga_6","select":["p","node_key"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["p","node_key"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  assert_eq(semantic(actual), semantic(expected))
}

///|
test "Subgraph typed identity keys use query identifiers rather than JSON String keys" {
  let parsed = @query.parse_sga_call(
    "subgraph(nodes: {ids: [{`definition`: 'N', domain: 'domain', key: [1], key_types: [{kind: 'number'}]}]})",
    syntax_limits(),
  ).unwrap()
  assert_eq(parsed.arguments, [
    (
      "nodes",
      @query.ObjectValue([
        (
          "ids",
          @query.ListValue([
            @query.ObjectValue([
              ("definition", @query.TextValue("N")),
              ("domain", @query.TextValue("domain")),
              ("key", @query.ListValue([@query.NumberValue("1")])),
              (
                "key_types",
                @query.ListValue([
                  @query.ObjectValue([("kind", @query.TextValue("number"))]),
                ]),
              ),
            ]),
          ]),
        ),
      ]),
    ),
  ])
  assert_true(
    @query.parse_sga_call(
      "subgraph(nodes: {ids: [{\"definition\": 'N'}]})",
      syntax_limits(),
    )
    is Err({ issue: Syntax("Expected identifier"), .. }),
  )
}

///|
test "Subgraph source preserves predicates across inline, WITH and MATCH boundaries" {
  let prefix = graph_rows_prefix() +
    ", selected AS (FROM g |> node_rows() |> WHERE node_key = 1 |> SELECT id) "
  for
    suffix in [
      "FROM g |> subgraph(nodes: {from: selected, id: `id`}, edges: {literal: false}) |> node_rows() |> SELECT node_key, name",
      ", `slice` AS (FROM g |> normalize_graph() |> subgraph(nodes: {from: selected, id: `id`})) FROM `slice` |> edge_rows() |> SELECT edge_key",
      "FROM GRAPH g |> subgraph(nodes: {from: selected, id: `id`}) |> MATCH WALK (a:Node) |> SELECT a.name",
      "FROM g |> subgraph(nodes: {from: selected, id: `id`}) |> match_nodes(definition: 'n', bindings: {identity: `element`}, where: {literal: true}, fields: [`name`, `element`]) |> SELECT name, element",
      ", matched AS (FROM g |> subgraph(nodes: {from: selected, id: `id`}) |> match_edges(definition: 'E', label: 'r', bindings: {identity: `edge`, source: `source`, target: `target`}, fields: [`target`, `edge`, `source`])) FROM matched |> SELECT target, edge, source",
    ] {
    let actual = compile_with_set(prefix + suffix)
    match
      @check.check_parsed_with_evidence(
        actual,
        graph_rows_environment(),
        None,
        [],
        graph_rows_check_limits(),
      ) {
      Checked(_) => ()
      Rejected(diagnostic) => graph_rows_rejected(diagnostic)
      NeedsInputs(_) => fail("Subgraph adds no acquisition")
    }
  }
}

///|
test "Subgraph source retains malformed and unadapted bodies for common refusal" {
  for
    call in [
      "subgraph()", "subgraph(nodes: {ids: []})", "subgraph(nodes: {from: selected, id: `missing`})",
      "subgraph(nodes: {from: selected, id: `node_key`})", "subgraph(nodes: {from: selected, id: `id`}, edges: {literal: 1})",
      "subgraph(nodes: {from: selected, id: `id`}, extra: true)",
      // The adopted where selector is a separate common support gap. Keep its
      // authored expression and let that owner reject it before admission.
       "subgraph(nodes: {where: {literal: true}})",
    ] {
    let source = graph_rows_prefix() +
      ", selected AS (FROM g |> node_rows() |> SELECT id, node_key) FROM g |> " +
      call +
      " |> node_rows() |> SELECT node_key"
    // The current WITH owner statically checks every authored binding and
    // continuation. Preserve the malformed body and its common typed cause.
    if call == "subgraph(nodes: {from: selected, id: `missing`})" {
      assert_true(classified_graph_source(source) is Err(UnknownColumn))
      continue
    }
    match classified_graph_source(source) {
      Err(BindingPreparation(LocalProgram(Pipeline(_, issue)))) =>
        match call {
          "subgraph()"
          | "subgraph(nodes: {from: selected, id: `id`}, extra: true)" =>
            assert_eq(issue.kind, @pipeline.InvalidBody)
          "subgraph(nodes: {ids: []})" =>
            assert_eq(issue.kind, @pipeline.GraphMatch(Structure(InvalidBody)))
          "subgraph(nodes: {from: selected, id: `node_key`})" =>
            assert_true(
              issue.kind is @pipeline.GraphMatch(Structure(ContractMismatch(_))),
            )
          "subgraph(nodes: {from: selected, id: `id`}, edges: {literal: 1})" =>
            assert_eq(issue.kind, @pipeline.GraphMatch(ExpectedBoolean))
          "subgraph(nodes: {where: {literal: true}})" =>
            assert_eq(
              issue.kind,
              @pipeline.GraphMatch(Structure(UnsupportedGraphOperation)),
            )
          _ => fail("undeclared malformed Subgraph control")
        }
      _ => fail("expected common static Subgraph refusal: " + call)
    }
  }
}

///|
test "Subgraph source keeps producer references and Carrier transitions scoped" {
  for
    (suffix, reference) in [
      (
        "FROM g |> subgraph(nodes: {from: missing, id: `id`}) |> node_rows() |> SELECT node_key",
        "missing",
      ),
      (
        ", slice AS (FROM g |> subgraph(nodes: {from: later, id: `id`})), later AS (FROM g |> node_rows()) FROM slice |> node_rows() |> SELECT node_key",
        "later",
      ),
      (
        "FROM g |> subgraph(nodes: {from: g, id: `id`}) |> node_rows() |> SELECT node_key",
        "g",
      ),
    ] {
    let script = @query.parse_query_script(
      graph_rows_prefix() + suffix,
      syntax_limits(),
    ).unwrap()
    assert_true(
      exact_unresolved_relation(
        @query_program.compile_query_script(
          script,
          { ..fixture_context(), inputs: [], },
          construction_limits(),
        ),
        [(reference, false)],
      ),
      msg=suffix,
    )
  }
  let script = @query.parse_query_script(
    graph_rows_prefix() +
    "FROM g |> node_rows() |> subgraph(nodes: {ids: []}) |> SELECT node_key",
    syntax_limits(),
  ).unwrap()
  assert_true(
    @query_program.compile_query_script(
      script,
      { ..fixture_context(), inputs: [], },
      construction_limits(),
    )
    is Err(InvalidQuery),
  )
}
