///|
test "nested WITH preserves lexical qualifiers within the original budgets" {
  let text = "WITH chosen AS (WITH hidden AS (SELECT a FROM rows) SELECT hidden.a FROM hidden) SELECT a FROM chosen"
  let query = @query_syntax.parse_query(text, query_limits()).unwrap()
  assert_eq(@query_syntax.query_binding_count(query), 2)
  let nested = @query_syntax.query_binding_at(query, 0).unwrap()
  assert_true(nested.name.value != "hidden")
  let chosen = @query_syntax.query_binding_at(query, 1).unwrap()
  assert_eq(@query_syntax.relation(chosen.query), [nested.name])
  assert_eq(
    @query_syntax.relation_alias(chosen.query),
    Some({ value: "hidden", quoted: false, }),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_cte_count: 1, })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_work: 10, })
    is Err(_),
  )
  let collision = @query_syntax.parse_query(
    "WITH aql_cte_scope_0 AS (SELECT a FROM rows), chosen AS (WITH hidden AS (SELECT a FROM aql_cte_scope_0) SELECT a FROM hidden) SELECT a FROM chosen",
    query_limits(),
  ).unwrap()
  assert_eq(
    @query_syntax.query_binding_at(collision, 1).unwrap().name.value,
    "aql_cte_scope_1",
  )
}

///|
test "derived sources share SELECT and Pipe query heads" {
  for
    text in [
      "SELECT a FROM (SELECT a FROM rows WHERE a > 0) AS selected", "SELECT a FROM (FROM rows |> WHERE a > 0 |> SELECT a) AS selected",
      "SELECT a FROM (SELECT a FROM rows |> WHERE a > 0) AS selected", "FROM (FROM rows |> SELECT a |> WHERE a > 0) AS selected |> SELECT a",
      "WITH chosen AS (SELECT a FROM rows ORDER BY a LIMIT 1) SELECT a FROM chosen",
    ] {
    let query = match @query_syntax.parse_query(text, query_limits()) {
      Ok(query) => query
      Err(_) => fail(text)
    }
    assert_eq(@query_syntax.query_binding_count(query), 1)
    assert_eq(
      @query_syntax.operation_count(
        @query_syntax.query_binding_at(query, 0).unwrap().query,
      ),
      if text.contains("LIMIT") {
        3
      } else {
        2
      },
    )
  }
}

///|
test "nested Pipe source uses the original query budgets and source origin" {
  let text = "SELECT a FROM (FROM rows |> WHERE a > 0 |> SELECT a) AS chosen"
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_cte_count: 1, })
    is Ok(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_cte_count: 0, })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_syntax_nodes: 1, })
    is Err(_),
  )
  let query = @query_syntax.parse_query(
    text,
    query_limits(),
    source_path="derived.pipe",
  ).unwrap()
  let inner = @query_syntax.query_binding_at(query, 0).unwrap().query
  guard @query_syntax.operation_at(inner, 0) is Some(Where(expression)) else {
    fail("WHERE is first")
  }
  let span = @origin.span(
    @query_syntax.expression_origin(
      expression,
      @query_syntax.expression_root(expression),
    ).unwrap(),
  )
  assert_eq(span.source_path, "derived.pipe")
  assert_eq(span.start_line, 1)
  // Predicate `a` follows the 34-character authored prefix through WHERE.
  assert_eq(span.start_column, 35)
}

///|
test "nested relational query stops at its own boundary" {
  for
    text in [
      "SELECT a FROM (FROM rows |> SELECT a;) AS selected", "SELECT a FROM (FROM rows |> SELECT a AS selected",
      "SELECT a FROM (FROM rows |> INFER task ITEM KEY (a) INPUT (n = a) AS outcome) AS selected",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "parenthesized and set query bodies share bounded source classification" {
  assert_true(
    @query_syntax.starts_query(
      "(/* head */ SELECT a FROM rows)",
      query_limits().lexical,
    ).unwrap(),
  )
  assert_true(
    @query_syntax.starts_sql("((SELECT a FROM rows))", query_limits().lexical).unwrap(),
  )
  assert_false(
    @query_syntax.starts_sql("(FROM rows |> SELECT a)", query_limits().lexical).unwrap(),
  )
  for
    text in [
      "(SELECT a FROM rows)", "WITH chosen AS (SELECT a FROM rows UNION ALL SELECT a FROM rows) SELECT a FROM chosen",
      "SELECT a FROM rows UNION ALL (FROM rows |> SELECT a)", "FROM rows |> UNION ALL (SELECT a FROM rows UNION ALL SELECT a FROM rows) |> WHERE a > 0",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Ok(_),
      msg=text,
    )
  }
  assert_true(
    @query_syntax.parse_query("(SELECT a FROM rows)", {
      ..query_limits(),
      max_cte_count: 0,
    })
    is Err(_),
  )
  let text = "(".repeat(33) + "SELECT a FROM rows" + ")".repeat(33)
  assert_true(@query_syntax.parse_query(text, query_limits()) is Err(_))
  for
    text in [
      "(SELECT a FROM rows;)", "(FROM rows |> INFER task ITEM KEY (a) INPUT (n = a) AS outcome)",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "Pure derived Graph to Relation retains the graph source and projection" {
  let query = @query_syntax.parse_query(
    "SELECT id FROM (FROM GRAPH g |> MATCH WALK (n) |> SELECT n.id) AS selected",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(query), 1)
  let body = @query_syntax.query_binding_at(query, 0).unwrap().query
  assert_true(@query_syntax.graph_query(body) is Some(_))
  assert_eq(@query_syntax.relation(body), [{ value: "g", quoted: false, }])
  assert_eq(
    @query_syntax.relation_alias(query),
    Some({ value: "selected", quoted: false, }),
  )
}
