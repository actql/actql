///|
test "SQL SHA256 reaches lowering and still refuses an invalid argument count" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  assert_true(
    @source_frontend.lower("SELECT SHA256('a') AS result", Sql, Some(context))
    is Ok(_),
  )
  assert_true(
    @source_frontend.lower(
      "SELECT SHA256('a', 'b') AS result",
      Sql,
      Some(context),
    )
    is Err(QueryLowering(Expression({ issue: InvalidArguments, .. }))),
  )
}

///|
test "current date retains the SQL query-time boundary without selecting timezone arguments" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  for source in ["SELECT CURRENT_DATE AS x", "SELECT CURRENT_DATE() AS x"] {
    assert_true(
      @source_frontend.lower(source, Sql, Some(context)) is Ok(_),
      msg=source,
    )
  }
  assert_true(
    @source_frontend.lower(
      "SELECT CURRENT_DATE('UTC') AS x",
      Sql,
      Some(context),
    )
    is Err(QueryLowering(Expression({ issue: InvalidArguments, .. }))),
  )
}

///|
test "aggregate window defaults keep missing frame and order as authored" {
  for expression in ["SUM(id) OVER ()", "COUNT(*) OVER (ORDER BY id)"] {
    let lowered = @source_frontend.lower(
      "SELECT " + expression + " AS result FROM records",
      Sql,
      Some(test_context()),
    ).unwrap()
    assert_true(lowered.document.contains("\"analytic\":"), msg=expression)
    assert_true(!lowered.document.contains("\"frame\":"), msg=expression)
  }
}

///|
test "original unkeyed ARRAY_AGG queries preserve separate syntax and candidate key refusals" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  let fixture = "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) "
  assert_true(
    @source_frontend.lower(
      fixture + "SELECT ARRAY_AGG(n) AS x FROM t",
      Sql,
      Some(context),
    )
    is Err(QuerySyntax({ issue: AggregateOrderRequired, .. })),
  )
  assert_true(
    @source_frontend.lower(
      fixture + "SELECT ARRAY_AGG(n ORDER BY n) AS x FROM t",
      Sql,
      Some(context),
    )
    is Err(
      QueryLowering(
        BindingPreparation(
          LocalProgram(Order(_, PipelineOrder({ kind: UnresolvedOrder, .. }))),
        ),
      ),
    ),
  )
}

///|
test "REGEXP_CONTAINS reaches the checked source-free SQL entrance" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  let prepared = @source_frontend.lower(
    "SELECT REGEXP_CONTAINS('abc', 'b') AS result",
    Sql,
    Some(context),
  ).unwrap()
  assert_true(prepared.document.contains("\"regex_match\":"))
}

///|
test "REGEXP_EXTRACT reaches the checked source-free SQL entrance" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  let prepared = @source_frontend.lower(
    "SELECT REGEXP_EXTRACT('abc', '(b)') AS result",
    Sql,
    Some(context),
  ).unwrap()
  assert_true(prepared.document.contains("\"regex_extract\":"))
  assert_false(prepared.document.contains("\"capture\":"))
}

///|
test "REGEXP_REPLACE reaches the checked source-free SQL entrance" {
  let context = @source_frontend.bind_query_context([], "fixture.environment").unwrap()
  let prepared = @source_frontend.lower(
    "SELECT REGEXP_REPLACE('abc', 'b(.)', r'[\\0,\\1]') AS result",
    Sql,
    Some(context),
  ).unwrap()
  assert_true(prepared.document.contains("\"regex_replace\":"))
  assert_true(prepared.document.contains("\"dialect\":\"googlesql\""))
}
