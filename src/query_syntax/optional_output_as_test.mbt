///|
test "optional output AS retains names in SQL Pipe and aggregate projections" {
  for
    text in [
      "SELECT id next_id FROM records WHERE id > 0 ORDER BY next_id", "FROM records |> SELECT id `next_id` |> ORDER BY next_id",
      "FROM records |> EXTEND id + 1 next_id |> SELECT next_id", "SELECT COUNT(*) n FROM records",
      "FROM records |> AGGREGATE COUNT(*) n", "FROM records |> SELECT ALL id next_id |> ORDER BY next_id",
      "SELECT COUNT(*) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) n FROM records",
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    let mut found = false
    for index in 0..<@query_syntax.operation_count(query) {
      match @query_syntax.operation_at(query, index) {
        Some(Select(projections, _))
        | Some(Extend(projections))
        | Some(Group(_, projections, _)) =>
          for projection in projections {
            if projection.name is Some(_) {
              found = true
            }
          }
        _ => ()
      }
    }
    assert_true(found, msg=text)
  }
  let query = @query_syntax.parse_query(
    "SELECT 1 `FROM`, 'hello' `GROUP`",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 0) {
    Some(Select(projections, _)) => {
      assert_eq(projections[0].name, Some({ value: "FROM", quoted: true, }))
      assert_eq(projections[1].name, Some({ value: "GROUP", quoted: true, }))
    }
    _ => fail("expected two authored quoted output aliases")
  }
}

///|
test "optional AS does not swallow clause starters or incomplete syntax" {
  for
    text in [
      "SELECT id FROM records WHERE id > 0 ORDER BY id LIMIT 1", "SELECT id FROM records UNION ALL SELECT id FROM records ORDER BY id",
      "SELECT id, COUNT(*) n FROM records GROUP BY id HAVING n > 0 ORDER BY id",
      "SELECT 1 id WHERE TRUE", "SELECT 1 id;",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Ok(_),
      msg=text,
    )
  }
  for
    text in [
      "SELECT 1 QUALIFY TRUE", "SELECT 1 WINDOW w", "SELECT 1 id extra", "SELECT 1 id FROM",
      "SELECT COUNT(*) AS", "SELECT * alias FROM records",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits())
      is Err({ issue: Syntax(_), .. }),
      msg=text,
    )
  }
}

///|
test "an unnamed whole SQL aggregate retains no authored output alias" {
  let query = @query_syntax.parse_query(
    "SELECT COUNT(*) FROM records",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 1) {
    Some(Select(projections, _)) => {
      assert_eq(projections.length(), 1)
      assert_eq(projections[0].name, None)
      assert_true(projections[0].aggregate is Some(_))
    }
    _ => fail("GROUP is followed by the authored aggregate projection")
  }
}

///|
test "an unnamed whole window retains no authored output alias" {
  for
    source in [
      "SELECT ROW_NUMBER() OVER (ORDER BY id) FROM records", "FROM records |> SELECT ROW_NUMBER() OVER (ORDER BY id)",
    ] {
    let query = @query_syntax.parse_query(source, query_limits()).unwrap()
    let mut count = 0
    for index in 0..<@query_syntax.operation_count(query) {
      if @query_syntax.operation_at(query, index)
        is Some(Select(projections, _)) {
        assert_eq(projections.length(), 1)
        assert_eq(projections[0].name, None)
        assert_true(projections[0].analytic is Some(_))
        count += 1
      }
    }
    assert_eq(count, 1)
  }
  assert_true(
    @query_syntax.parse_query(
      "FROM records |> EXTEND ROW_NUMBER() OVER (ORDER BY id)",
      query_limits(),
    )
    is Err({ issue: Syntax(_), .. }),
  )
}
