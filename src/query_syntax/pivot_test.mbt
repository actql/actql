///|
test "Pipe PIVOT retains aggregate columns values aliases and prefix" {
  let query = @query_syntax.parse_query(
    "FROM rows |> PIVOT(MIN(r.amount) AS m FOR r.status IN ('z' AS last, \"a\" first)) AS `current`",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 0) {
    Some(Pivot(clause)) => {
      assert_eq(clause.function_name, "MIN")
      assert_eq(clause.argument.map(part => part.value), ["r", "amount"])
      assert_eq(clause.column.map(part => part.value), ["r", "status"])
      assert_eq(clause.prefix.unwrap().value, "m")
      assert_eq(clause.values.map(pair => (pair.0, pair.1.unwrap().value)), [
        ("z", "last"),
        ("a", "first"),
      ])
    }
    _ => fail("expected a retained pivot")
  }
  assert_true(@query_syntax.operation_at(query, 1) is Some(Alias(_)))
}

///|
test "Pipe PIVOT rejects unsupported shapes without changing their meaning" {
  for
    source in [
      "FROM rows |> PIVOT(SUM(*) FOR status IN ('open'))", "FROM rows |> PIVOT(SUM(MAX(amount)) FOR status IN ('open'))",
      "FROM rows |> PIVOT(COUNT(DISTINCT amount) FOR status IN ('open'))", "FROM rows |> PIVOT(COUNT(amount), MIN(amount) FOR status IN ('open'))",
      "FROM rows |> PIVOT(COUNT(amount) FOR status IN ())", "FROM rows |> PIVOT(COUNT(amount) FOR status IN (@p))",
      "FROM rows |> PIVOT(COUNT(amount) FOR status IN (NULL))", "FROM rows |> PIVOT(COUNT(amount) FOR status IN (1))",
    ] {
    assert_true(
      @query_syntax.parse_query(source, query_limits())
      is Err({ issue: Syntax(_), .. }),
      msg=source,
    )
  }
}

///|
test "PIVOT scalar argument AST keeps column references separately from the evaluated output" {
  let query = @query_syntax.parse_query(
    "FROM rows |> PIVOT(SUM(r.amount + 1) FOR r.status IN ('open'))",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 0) {
    Some(Pivot(clause)) => {
      assert_true(clause.argument.is_empty())
      assert_true(clause.argument_expression is Some(_))
      assert_eq(clause.column.map(part => part.value), ["r", "status"])
    }
    _ => fail("expected PIVOT expression")
  }
}

///|
test "PIVOT scalar argument cannot contain another aggregate call" {
  assert_true(
    @query_syntax.parse_query(
      "FROM rows |> PIVOT(SUM(AVG(amount) + 1) FOR status IN ('open'))",
      query_limits(),
    )
    is Err({ issue: Syntax("PIVOT argument cannot contain an aggregate"), .. }),
  )
}

///|
test "PIVOT COUNT star keeps its distinct argument role and the axis path" {
  let query = @query_syntax.parse_query(
    "FROM rows |> PIVOT(COUNT(*) AS n FOR r.status IN ('open' AS first))",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 0) {
    Some(Pivot(clause)) => {
      assert_eq(clause.function_name, "COUNT")
      assert_true(clause.count_star)
      assert_true(clause.argument.is_empty())
      assert_eq(clause.column.map(part => part.value), ["r", "status"])
      assert_eq(clause.prefix.unwrap().value, "n")
    }
    _ => fail("COUNT star must remain a PIVOT")
  }
}

///|
test "PIVOT grouping retains the decoded String bucket and explicit alias" {
  let query = @query_syntax.parse_query(
    "FROM rows |> PIVOT(COUNT(amount) FOR status IN ((('open')) AS opened, (\"closed\")))",
    query_limits(),
  ).unwrap()
  match @query_syntax.operation_at(query, 0) {
    Some(Pivot(clause)) => {
      assert_eq(clause.values[0].0, "open")
      assert_eq(clause.values[0].1.unwrap().value, "opened")
      assert_eq(clause.values[1].0, "closed")
      assert_true(clause.values[1].1 is None)
    }
    _ => fail("grouped literals must remain ordinary PIVOT buckets")
  }
}

///|
test "PIVOT grouping does not admit parameters other scalar types or computed values" {
  for value in ["((@p))", "((1))", "((NULL))", "(('o' || 'pen'))"] {
    let result = @query_syntax.parse_query(
      "FROM rows |> PIVOT(COUNT(amount) FOR status IN (" + value + "))",
      query_limits(),
    )
    assert_true(
      result
      is Err(
        { issue: Syntax("PIVOT currently requires constant String values"), .. },
      ),
      msg=value,
    )
  }
}
