///|
test "grouped LIMIT and OFFSET retain distinct integer and Parameter roles" {
  for
    text in [
      "SELECT id FROM orders ORDER BY id LIMIT ((@count)) OFFSET (@skip)", "FROM orders |> ORDER BY id |> LIMIT (@count) OFFSET ((@skip))",
      "SELECT id FROM orders UNION ALL SELECT id FROM orders ORDER BY id LIMIT ((@count)) OFFSET (@skip)",
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    let last = if @query_syntax.set_part_count(query) == 0 {
      @query_syntax.operation_at(
        query,
        @query_syntax.operation_count(query) - 1,
      )
    } else {
      @query_syntax.final_operation_at(
        query,
        @query_syntax.final_operation_count(query) - 1,
      )
    }
    assert_true(
      last is Some(Limit(BoundParameter("count"), BoundParameter("skip"))),
    )
  }
  for
    (text, expected_count, expected_offset) in [
      ("LIMIT ((2)) OFFSET (0)", 2L, 0L),
      ("LIMIT (9007199254740991)", 9007199254740991L, 0L),
    ] {
    let query = @query_syntax.parse_query(
      "SELECT id FROM orders " + text,
      query_limits(),
    ).unwrap()
    guard @query_syntax.operation_at(
        query,
        @query_syntax.operation_count(query) - 1,
      )
      is Some(Limit(Integer(count), Integer(offset))) else {
      fail("Grouped literals must retain ordinary integer slots")
    }
    assert_eq(count, expected_count)
    assert_eq(offset, expected_offset)
  }
  let quoted = @query_syntax.parse_query(
    "SELECT id FROM orders LIMIT (@`COUNT`) OFFSET ((1))",
    query_limits(),
  ).unwrap()
  assert_true(
    @query_syntax.operation_at(
      quoted,
      @query_syntax.operation_count(quoted) - 1,
    )
    is Some(Limit(BoundParameter("COUNT"), Integer(1L))),
  )
}

///|
test "grouped LIMIT does not fold expressions or weaken the integer domain" {
  for
    operand in [
      "(id)", "(@p + 1)", "((2 + 1))", "(NULL)", "('2')", "(-2)", "(@p.id)",
    ] {
    for clause in ["LIMIT " + operand, "LIMIT 1 OFFSET " + operand] {
      assert_true(
        @query_syntax.parse_query(
          "SELECT id FROM orders " + clause,
          query_limits(),
        )
        is Err({ issue: Syntax("Expected integer literal or parameter"), .. }),
        msg=clause,
      )
    }
  }
  assert_true(
    @query_syntax.parse_query("SELECT id FROM orders LIMIT (0)", query_limits())
    is Err({ issue: Syntax("Expected positive integer literal"), .. }),
  )
  for operand in ["(1.5)", "(9007199254740992)"] {
    assert_true(
      @query_syntax.parse_query(
        "SELECT id FROM orders LIMIT " + operand,
        query_limits(),
      )
      is Err({ issue: Syntax("Integer literal exceeds safe range"), .. }),
    )
  }
}

///|
test "grouped LIMIT uses existing expression depth and node budgets" {
  let limits = query_limits()
  assert_true(
    @query_syntax.parse_query("SELECT id FROM orders LIMIT (((2)))", {
      ..limits,
      expression: { ..limits.expression, max_depth: 3, },
    })
    is Err({ issue: Syntax("Expression depth limit"), .. }),
  )
  assert_true(
    @query_syntax.parse_query("SELECT id FROM orders LIMIT ((2))", {
      ..limits,
      expression: { ..limits.expression, max_nodes: 3, },
    })
    is Err({ issue: Syntax("Expression node limit"), .. }),
  )
}
