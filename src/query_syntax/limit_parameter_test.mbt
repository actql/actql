///|
test "LIMIT Parameters preserve count offset and omitted offset" {
  for
    text in [
      "SELECT id FROM orders ORDER BY id LIMIT @count OFFSET @skip", "FROM orders |> ORDER BY id |> LIMIT @count OFFSET @skip",
      "SELECT id FROM orders UNION ALL SELECT id FROM orders ORDER BY id LIMIT @count OFFSET @skip",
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
  let query = @query_syntax.parse_query(
    "SELECT id FROM orders LIMIT @count",
    query_limits(),
  ).unwrap()
  assert_true(
    @query_syntax.operation_at(query, @query_syntax.operation_count(query) - 1)
    is Some(Limit(BoundParameter("count"), Integer(0L))),
  )
  let query = @query_syntax.parse_query(
    "SELECT id FROM orders LIMIT 2 OFFSET @skip",
    query_limits(),
  ).unwrap()
  assert_true(
    @query_syntax.operation_at(query, @query_syntax.operation_count(query) - 1)
    is Some(Limit(Integer(2L), BoundParameter("skip"))),
  )
}

///|
test "LIMIT Parameters refuse row expressions and partial parameter operands" {
  for operand in ["@p + 1", "id", "NULL", "'1'", "-@p", "@p.id"] {
    for clause in ["LIMIT " + operand, "LIMIT 1 OFFSET " + operand] {
      assert_true(
        @query_syntax.parse_query(
          "SELECT id FROM orders " + clause,
          query_limits(),
        )
        is Err({ issue: Syntax(_), .. }),
        msg=clause,
      )
    }
  }
}
