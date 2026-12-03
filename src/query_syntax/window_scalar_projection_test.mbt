///|
test "window expression operands retain source spans and private output ownership" {
  let text = "SELECT id, ROW_NUMBER() OVER (ORDER BY id) + 1 AS pos FROM orders"
  let parsed = @query_syntax.parse_query(
    text,
    query_limits(),
    source_path="operand.sql",
  ).unwrap()
  guard @query_syntax.operation_at(parsed, 0)
    is Some(AnalyticExpressions(projections, names)) else {
    fail("embedded windows require explicit private bindings")
  }
  assert_eq(names.length(), 1)
  assert_eq(names[0].value, "aql_select_window_0")
  assert_eq(projections.length(), 3)
  guard @query_syntax.operation_at(parsed, 1) is Some(Select(selected, false)) else {
    fail("ordinary projection is required")
  }
  let expression = selected[1].expression.unwrap()
  assert_true(
    @query_syntax.expression_node(
      expression,
      @query_syntax.expression_root(expression),
    ).unwrap().kind
    is Binary("+", _, _),
  )
  for index in 0..<@query_syntax.expression_node_count(expression) {
    if @query_syntax.expression_node(expression, index).unwrap().kind
      is Reference(path) &&
      path == [names[0]] {
      let span = @origin.span(
        @query_syntax.expression_origin(expression, index).unwrap(),
      )
      assert_eq(span.source_path, "operand.sql")
      assert_eq(span.start_column, 12)
      assert_eq(span.end_column, 43)
    }
  }
}

///|
test "window expression extraction retains ordinary parser budgets and invalid placement" {
  let text = "SELECT ROW_NUMBER() OVER (ORDER BY id) + 1 AS pos FROM orders"
  let limits = query_limits()
  assert_true(
    @query_syntax.parse_query(text, {
      ..limits,
      expression: { ..limits.expression, max_nodes: 1, },
    })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..limits, max_syntax_nodes: 1, })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..limits, max_work: 1, }) is Err(_),
  )
  for
    invalid in [
      "SELECT ROW_NUMBER() OVER (ORDER BY id) + AS pos FROM orders", "SELECT id FROM orders WHERE ROW_NUMBER() OVER (ORDER BY id) > 1",
      "FROM orders |> EXTEND ROW_NUMBER() OVER (ORDER BY id) + AS pos",
    ] {
    assert_true(
      @query_syntax.parse_query(invalid, limits)
      is Err({ issue: Syntax(_), .. }),
      msg=invalid,
    )
  }
}

///|
test "EXTEND scalar window operands use the adopted private analytic binding" {
  let text = "FROM orders |> EXTEND ROW_NUMBER() OVER (ORDER BY id) + 1 AS pos"
  let parsed = @query_syntax.parse_query(text, query_limits()).unwrap()
  guard @query_syntax.operation_at(parsed, 0)
    is Some(AnalyticExpressions(projections, names)) else {
    fail("EXTEND window operands require explicit private bindings")
  }
  assert_eq(names.length(), 1)
  assert_eq(names[0].value, "aql_select_window_0")
  assert_eq(projections.length(), 2)
  guard @query_syntax.operation_at(parsed, 1) is Some(Extend(extended)) else {
    fail("EXTEND retains its ordinary scalar continuation")
  }
  assert_eq(extended.length(), 1)
  assert_eq(extended[0].name.unwrap().value, "pos")
  let expression = extended[0].expression.unwrap()
  assert_true(
    @query_syntax.expression_node(
      expression,
      @query_syntax.expression_root(expression),
    ).unwrap().kind
    is Binary("+", _, _),
  )
}
