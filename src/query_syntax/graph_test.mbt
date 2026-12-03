///|
test "Graph LABELS property annotation is retired at the authored token" {
  let prefix = "FROM GRAPH g "
  let source = prefix +
    "LABELS {\"node\":{\"field\":\"entity_type\"}} |> MATCH WALK (a:Node) |> SELECT a.id"
  match @query_syntax.parse_query(source, query_limits()) {
    Err({ issue: Syntax(message), span: Some(span), }) => {
      assert_eq(message, "Graph LABELS annotation is retired")
      assert_eq(span.start_byte, 13)
    }
    _ => fail("retired LABELS must not reach lowering")
  }
}

///|
test "Graph MATCH retains source labels, mode and directed occurrences" {
  let query = @query_syntax.parse_query(
    "FROM GRAPH crm_graph |> MATCH ACYCLIC (a:Account)-[e:HAS_CONTACT]->(b:Contact) |> SELECT a.name AS account_name;",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.relation(query), [
    { value: "crm_graph", quoted: false, },
  ])
  let graph = @query_syntax.graph_query(query).unwrap()
  let pattern = graph.pattern.unwrap()
  assert_eq(pattern.mode, Acyclic)
  assert_eq(pattern.nodes.length(), 2)
  assert_eq(pattern.edges.length(), 1)
  assert_eq(pattern.nodes[0].variable.unwrap().value, "a")
  assert_eq(pattern.nodes[0].label.unwrap().value, "Account")
  assert_eq(pattern.edges[0].variable.unwrap().value, "e")
  assert_eq(pattern.edges[0].label.unwrap().value, "HAS_CONTACT")
  assert_eq(pattern.edges[0].direction, "out")
  assert_eq(pattern.nodes[1].label.unwrap().value, "Contact")
  assert_eq(@query_syntax.operation_count(query), 1)
}

///|
test "Graph MATCH retains bounded path and local property expressions" {
  let query = @query_syntax.parse_query(
    "FROM GRAPH g |> MATCH p = ACYCLIC (a {id: 'missing'})-[:R]->{1,2}(b) |> SELECT b.id;",
    query_limits(),
  ).unwrap()
  let pattern = @query_syntax.graph_query(query).unwrap().pattern.unwrap()
  assert_eq(pattern.path_name.unwrap().value, "p")
  assert_eq(pattern.edges[0].min_hops, 1L)
  assert_eq(pattern.edges[0].max_hops, 2L)
  assert_true(pattern.edges[0].quantified)
  assert_true(pattern.nodes[0].constraint is Some(Properties(_)))
  assert_true(pattern.edges[0].constraint is None)
}

///|
test "Graph WHERE starts anonymous constraints but quoted WHERE remains a name" {
  for
    (text, edge) in [
      ("FROM GRAPH g |> MATCH WALK (WHERE id = 1) |> SELECT id", false),
      (
        "FROM GRAPH g |> MATCH WALK (a)-[WHERE src = 1]->(b) |> SELECT b.id", true,
      ),
    ] {
    let pattern = @query_syntax.graph_query(
      @query_syntax.parse_query(text, query_limits()).unwrap(),
    ).unwrap().pattern.unwrap()
    if edge {
      assert_true(pattern.edges[0].variable is None)
      assert_true(pattern.edges[0].constraint is Some(Predicate(_)))
    } else {
      assert_true(pattern.nodes[0].variable is None)
      assert_true(pattern.nodes[0].constraint is Some(Predicate(_)))
    }
  }
  let named = @query_syntax.graph_query(
    @query_syntax.parse_query(
      "FROM GRAPH g |> MATCH WALK (`WHERE` WHERE id = 1)-[`WHERE` WHERE src = 1]->(b) |> SELECT `WHERE`.id",
      query_limits(),
    ).unwrap(),
  ).unwrap().pattern.unwrap()
  assert_true(named.nodes[0].variable.unwrap().quoted)
  assert_eq(named.nodes[0].variable.unwrap().value, "WHERE")
  assert_true(named.edges[0].variable.unwrap().quoted)
  assert_eq(named.edges[0].variable.unwrap().value, "WHERE")
}

///|
test "Graph MATCH rejects open, repeated and unowned patterns" {
  for
    text in [
      "FROM GRAPH g |> MATCH ACYCLIC (a)-[:R]->+(b) |> SELECT a.id", "FROM GRAPH g |> MATCH ACYCLIC (a)-[:R]->{1,}(b) |> SELECT a.id",
      "FROM GRAPH g |> MATCH ACYCLIC (a)-[:R]->{1,1}(b)-[:R]->(c) |> SELECT a.id",
      "FROM GRAPH g |> MATCH ACYCLIC (a)-[e:R]->{1,2}(b) |> SELECT a.id", "FROM GRAPH g |> MATCH WALK (a)-[:R]->{2,1}(b) |> SELECT a.id",
      "FROM GRAPH g |> MATCH UNKNOWN (a) |> SELECT a.id", "FROM GRAPH g |> MATCH WALK (a) |> MATCH WALK (b) |> SELECT a.id",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "Graph label syntax preserves membership without choosing a property" {
  let parsed = @query_syntax.parse_query(
    "FROM GRAPH g |> MATCH WALK (a:Account) |> SELECT a.id",
    query_limits(),
  ).unwrap()
  let graph = @query_syntax.graph_query(parsed).unwrap()
  assert_eq(
    graph.pattern.unwrap().nodes[0].label,
    Some({ value: "Account", quoted: false, }),
  )
}

///|
test "Graph MATCH uses the shared bounded query budget" {
  let text = "FROM GRAPH g |> MATCH WALK (a)-[:R]->(b) |> SELECT a.id"
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_syntax_nodes: 1, })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_query(text, {
      ..query_limits(),
      lexical: { ..limits(), max_tokens: 9, },
    })
    is Err(_),
  )
}

///|
test "retired Graph annotations have no alternate escape entry" {
  assert_true(
    @query_syntax.parse_query("SELECT \"id\" FROM rows", query_limits())
    is Ok(_),
  )
  for
    source in [
      "FROM GRAPH g LABELS {\"node\":{\"field\":\"entity_type\"}} |> MATCH WALK (a:Person)",
      "FROM GRAPH g LABELS {\"node\":{\"field\":\"entity_\\u0074ype\"}} |> MATCH WALK (a:Person)",
    ] {
    assert_true(
      @query_syntax.parse_query(source, query_limits())
      is Err({ issue: Syntax("Graph LABELS annotation is retired"), .. }),
      msg=source,
    )
  }
  assert_true(
    @query_syntax.parse_query(
      "FROM GRAPH g LABELS {\"node\":{\"field\":\"entity_\\x74ype\"}} |> MATCH WALK (a:Person)",
      query_limits(),
    )
    is Err(_),
  )
  for
    source in [
      "SELECT id AS \"name\" FROM rows", "SELECT id FROM \"rows\"", "SELECT \"memory\".\"main\".\"rows\" FROM rows",
    ] {
    assert_true(
      @query_syntax.parse_query(source, query_limits()) is Err(_),
      msg=source,
    )
  }
}

///|
test "Graph path mode defaults to WALK without changing shape or source bounds" {
  for
    source in [
      "FROM GRAPH g |> MATCH (a:Node) |> SELECT a.id", "FROM GRAPH g |> MATCH p = (a:Node)-[:R]->(b:Node) |> SELECT PATH_LENGTH(p) AS depth",
      "FROM GRAPH g |> MATCH (`WALK`:Node) |> SELECT `WALK`.id",
    ] {
    let pattern = @query_syntax.graph_query(
      @query_syntax.parse_query(source, query_limits()).unwrap(),
    ).unwrap().pattern.unwrap()
    assert_eq(pattern.mode, Walk)
    assert_true(pattern.start < pattern.end)
    assert_true(pattern.end <= source.length())
    assert_true(
      @query_syntax.parse_query(source, {
        ..query_limits(),
        max_syntax_nodes: 1,
      })
      is Err(_),
    )
  }
  let path = @query_syntax.graph_query(
    @query_syntax.parse_query(
      "FROM GRAPH g |> MATCH p = (a:Node)-[:R]->(b:Node) |> SELECT PATH_LENGTH(p) AS depth",
      query_limits(),
    ).unwrap(),
  ).unwrap().pattern.unwrap()
  assert_eq(path.path_name.unwrap().value, "p")
  assert_eq(path.nodes.length(), 2)
  assert_eq(path.edges.length(), 1)
  assert_eq(path.edges[0].direction, "out")
  assert_true(
    @query_syntax.parse_query(
      "FROM GRAPH g |> MATCH p = (a)-[:R]->{2,1}(b) |> SELECT PATH_LENGTH(p) AS depth",
      query_limits(),
    )
    is Err(_),
  )
}

///|
test "typed Graph source and unmarked MATCH leave Carrier checks to lowering" {
  for
    text in [
      "FROM GRAPH g |> SELECT id", "FROM g |> MATCH WALK (a:Node) |> SELECT a.id",
      "FROM rows |> MATCH WALK (a:Node) |> SELECT a.id",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Ok(_),
      msg=text,
    )
  }
}
