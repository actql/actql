///|
test "JOIN chain resolves every previous range and output alias" {
  for
    body in [
      "SELECT l.x AS y FROM seed AS l JOIN seed AS r ON l.x = r.x JOIN seed AS s ON r.x = s.x ORDER BY y + 1",
      "FROM seed AS l |> JOIN seed AS r ON l.x = r.x |> JOIN seed AS s ON r.x = s.x |> SELECT l.x AS y |> ORDER BY y + 1",
      "SELECT l.x AS y FROM seed AS l JOIN seed AS r ON l.x = r.x JOIN seed AS s ON l.x = s.x ORDER BY r.y + 1",
    ] {
    let program = checked_with_join(
      "WITH seed AS (FROM t |> SELECT x, y), joined AS (" +
      body +
      ") FROM joined |> SELECT y",
      join_order_context(),
    )
    let wire = semantic(program)
    assert_eq(@program.stage_count(program), 1)
    assert_eq(wire.split("\"join\":").count(), 3)
    assert_true(wire.contains("\"fields\":[\"y\"]"))
    assert_eq(wire.split("\"add\":").count(), 2)
  }
}

///|
test "JOIN chain USING merges only unqualified key visibility" {
  let program = checked_with_join(
    "WITH seed AS (FROM t |> SELECT x, y) SELECT x, l.y AS a, r.y AS b, s.y AS c FROM seed AS l JOIN seed AS r USING (x) JOIN seed AS s USING (x)",
    join_order_context(),
  )
  assert_true(
    semantic(program).contains("\"fields\":[\"x\",\"a\",\"b\",\"c\"]"),
  )
}

///|
test "JOIN chain rejects ambiguous and out of scope keys" {
  for
    suffix in [
      "SELECT x FROM seed AS l JOIN seed AS r ON l.x = r.x JOIN seed AS s ON r.x = s.x",
      "SELECT l.x FROM seed AS l JOIN seed AS r ON s.x = r.x JOIN seed AS s ON l.x = s.x",
      "SELECT l.x FROM seed AS l JOIN seed AS r ON l.x = r.x JOIN seed AS r ON l.x = r.x",
      "SELECT l.x FROM seed AS l JOIN seed AS r ON l.x = r.x JOIN seed AS s ON l.x > s.x",
    ] {
    assert_true(
      @query_program.compile_query_script(
        @query.parse_query_script(
          "WITH seed AS (FROM t |> SELECT x, y) " + suffix,
          syntax_limits(),
        ).unwrap(),
        join_order_context(),
        construction_limits(),
      )
      is Err(_),
      msg=suffix,
    )
  }
}

///|
test "standalone and CTE JOIN chains use the shared column scope" {
  for
    text in [
      "SELECT l.x AS y FROM t AS l JOIN t AS r ON l.x = r.x JOIN t AS s ON r.x = s.x ORDER BY y + 1",
      "WITH a AS (SELECT x, y FROM t), b AS (SELECT x, y FROM t), c AS (SELECT x, y FROM t) SELECT a.x AS y FROM a JOIN b ON a.x = b.x JOIN c ON b.x = c.x ORDER BY y + 1",
      "WITH a AS (SELECT x, y FROM t), joined AS (SELECT l.x AS y FROM a AS l JOIN a AS r ON l.x = r.x JOIN a AS s ON r.x = s.x) SELECT y FROM joined ORDER BY y + 1",
    ] {
    let program = @query_program.compile(
      @query.parse_query(text, syntax_limits()).unwrap(),
      join_order_context(),
      construction_limits(),
    ).unwrap()
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      Rejected(error) => raise @check.diagnostic_cause(error)
      _ => fail("JOIN chain inputs must be closed")
    }
    assert_eq(semantic(program).split("\"join\":").count(), 3)
    assert_true(semantic(program).contains("\"fields\":[\"y\"]"))
  }
}

///|
test "JOIN chain Program agrees with an independent existing-IR fixture" {
  // Authored from select/join/sort contracts, not copied from lowerer output.
  // All three ranges reference one Values producer. Only output y is public.
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.pipe_slots","stages":[{"id":"aql_chain_source_0","inputs":{},"steps":[{"values":{"schema":{"x":{"type":"number","nullable":false},"y":{"type":"number","nullable":false}},"rows":[{"x":1,"y":20},{"x":2,"y":10}]},"as":"t"}],"results":{"aql_chain_source_0":{"from":"t","fields":["x","y"]}}},{"id":"main","inputs":{"aql_chain_input_0":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}},"aql_chain_input_1":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}},"aql_chain_input_2":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}}},"steps":[{"from":"aql_chain_input_0","join":{"with":"aql_chain_input_1","kind":"inner","on":[{"left":"x","right":"x"}],"max_output_rows":1000,"select":{"aql_chain_column_2":"left.x","aql_chain_column_3":"left.y","aql_chain_column_4":"right.x","aql_chain_column_5":"right.y"}},"as":"aql_chain_join_3"},{"from":"aql_chain_join_3","join":{"with":"aql_chain_input_2","kind":"inner","on":[{"left":"aql_chain_column_4","right":"x"}],"max_output_rows":1000,"select":{"aql_chain_column_2":"left.aql_chain_column_2","aql_chain_column_3":"left.aql_chain_column_3","aql_chain_column_4":"left.aql_chain_column_4","aql_chain_column_5":"left.aql_chain_column_5","aql_chain_column_6":"right.x","aql_chain_column_7":"right.y"}},"as":"aql_chain_join_4"},{"from":"aql_chain_join_4","derive":{"aql_pipe_sort_7":{"add":[{"field":"aql_chain_column_2"},{"literal":1}]}}},{"sort":[{"field":"aql_pipe_sort_7","dir":"asc","nulls":"first"}]},{"select":[{"y":"aql_chain_column_2"}],"as":"aql_chain_result_5"}],"results":{"rows":{"from":"aql_chain_result_5","fields":["y"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  let generated = @query_program.compile(
    @query.parse_query(
      "SELECT l.x AS y FROM t AS l JOIN t AS r ON l.x = r.x JOIN t AS s ON r.x = s.x ORDER BY y + 1",
      syntax_limits(),
    ).unwrap(),
    join_order_context(),
    construction_limits(),
  ).unwrap()
  assert_eq(semantic(generated), semantic(expected))
  // Renaming is part of the JOIN projection, not an extra materialization.
  assert_false(semantic(generated).contains("aql_chain_seed_"))
}

///|
test "JOIN chain preserves shared CTE capture and rejected resource ceilings" {
  let program = checked_with_join(
    "WITH joined AS (WITH seed AS (FROM orders |> SELECT id) SELECT l.id FROM seed AS l JOIN seed AS r ON l.id = r.id JOIN seed AS s ON r.id = s.id) FROM joined |> SELECT id",
    { ..fixture_context(), captured_stage: Some("capture"), },
  )
  assert_eq(@program.stage_count(program), 2)
  assert_eq(semantic(program).split("\"stage\":\"capture\"").count(), 2)
  let query = @query.parse_query(
    "SELECT l.x FROM t AS l CROSS JOIN t AS r CROSS JOIN t AS s",
    syntax_limits(),
  ).unwrap()
  assert_true(
    @query_program.compile(query, join_order_context(), {
      ..construction_limits(),
      max_join_output_rows: Some(7L),
    })
    is Err(UnsupportedJoin),
  )
}

///|
test "JOIN chain DISTINCT reuses the selected expression after projection" {
  let program = checked_with_join(
    "WITH seed AS (FROM t |> SELECT x, y) SELECT DISTINCT l.x AS out FROM seed AS l JOIN seed AS m ON l.x = m.x JOIN seed AS r ON m.x = r.x ORDER BY l.x",
    join_order_context(),
  )
  assert_true(semantic(program).contains("\"field\":\"out\""))
  assert_true(
    @query_program.compile_query_script(
      @query.parse_query_script(
        "WITH seed AS (FROM t |> SELECT x, y) SELECT DISTINCT l.x AS out FROM seed AS l JOIN seed AS m ON l.x = m.x JOIN seed AS r ON m.x = r.x ORDER BY r.y",
        syntax_limits(),
      ).unwrap(),
      join_order_context(),
      construction_limits(),
    )
    is Err(_),
  )
}

///|
test "JOIN chain filters original left columns before assigning private slots" {
  // The first WHERE runs before the JOIN projection creates private slots.
  // Independently declare its input and predicate, both JOIN ports and the
  // output-alias sort. Quoting range names must not change those bindings.
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.pipe_slots","stages":[{"id":"aql_chain_source_0","inputs":{},"steps":[{"values":{"schema":{"x":{"type":"number","nullable":false},"y":{"type":"number","nullable":false}},"rows":[{"x":1,"y":20},{"x":2,"y":10}]},"as":"t"}],"results":{"aql_chain_source_0":{"from":"t","fields":["x","y"]}}},{"id":"main","inputs":{"aql_chain_input_0":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}},"aql_chain_input_1":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}},"aql_chain_input_2":{"result":{"stage":"aql_chain_source_0","result":"aql_chain_source_0"}}},"steps":[{"from":"aql_chain_input_0","filter":{"gt":[{"field":"x"},{"literal":1}]},"as":"aql_chain_filter_3"},{"from":"aql_chain_filter_3","join":{"with":"aql_chain_input_1","kind":"inner","on":[{"left":"x","right":"x"}],"max_output_rows":1000,"select":{"aql_chain_column_2":"left.x","aql_chain_column_3":"left.y","aql_chain_column_4":"right.x","aql_chain_column_5":"right.y"}},"as":"aql_chain_join_4"},{"from":"aql_chain_join_4","join":{"with":"aql_chain_input_2","kind":"inner","on":[{"left":"aql_chain_column_4","right":"x"}],"max_output_rows":1000,"select":{"aql_chain_column_2":"left.aql_chain_column_2","aql_chain_column_3":"left.aql_chain_column_3","aql_chain_column_4":"left.aql_chain_column_4","aql_chain_column_5":"left.aql_chain_column_5","aql_chain_column_6":"right.x","aql_chain_column_7":"right.y"}},"as":"aql_chain_join_5"},{"from":"aql_chain_join_5","derive":{"aql_pipe_sort_7":{"add":[{"field":"aql_chain_column_2"},{"literal":1}]}}},{"sort":[{"field":"aql_pipe_sort_7","dir":"asc","nulls":"first"}]},{"select":[{"y":"aql_chain_column_2"}],"as":"aql_chain_result_6"}],"results":{"rows":{"from":"aql_chain_result_6","fields":["y"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  for
    source in [
      "FROM t AS l |> WHERE l.x > 1 |> JOIN t AS r ON l.x = r.x |> JOIN t AS s ON r.x = s.x |> SELECT l.x AS y |> ORDER BY y + 1",
      "FROM t AS `l` |> WHERE `l`.`x` > 1 |> JOIN t AS `r` ON `l`.`x` = `r`.`x` |> JOIN t AS `s` ON `r`.`x` = `s`.`x` |> SELECT `l`.`x` AS y |> ORDER BY y + 1",
    ] {
    let generated = @query_program.compile(
      @query.parse_query(source, syntax_limits()).unwrap(),
      join_order_context(),
      construction_limits(),
    ).unwrap()
    assert_eq(semantic(generated), semantic(expected))
    match
      @check.check_parsed(generated, check_environment(), None, check_limits()) {
      Checked(_) => ()
      Rejected(error) => raise @check.diagnostic_cause(error)
      _ => fail("filtered JOIN chain Values must be closed")
    }
  }
}

///|
test "comma FROM joins use the existing bounded cross-join program" {
  let head = "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) "
  let context = { ..fixture_context(), inputs: [], }
  let direct = checked_with_join(
    head + "SELECT a.n AS a_n, b.n AS b_n FROM t AS a, t AS b ORDER BY a_n, b_n",
    context,
  )
  let explicit = checked_with_join(
    head +
    "SELECT a.n AS a_n, b.n AS b_n FROM t AS a CROSS JOIN t AS b ORDER BY a_n, b_n",
    context,
  )
  assert_eq(semantic(direct), semantic(explicit))
  assert_true(semantic(direct).contains("\"fields\":[\"a_n\",\"b_n\"]"))
}

///|
test "comma FROM joins preserve left-to-right scope and correlated arrays" {
  for
    (implicit, explicit) in [
      (
        "SELECT a.x AS p, b.x AS q, c.k AS r FROM t AS a, t AS b JOIN r AS c ON b.x = c.k ORDER BY p, q, r",
        "SELECT a.x AS p, b.x AS q, c.k AS r FROM t AS a CROSS JOIN t AS b JOIN r AS c ON b.x = c.k ORDER BY p, q, r",
      ),
      (
        "SELECT a.x AS p, v AS q FROM t AS a, UNNEST([a.x, a.y]) AS v ORDER BY p, q",
        "SELECT a.x AS p, v AS q FROM t AS a CROSS JOIN UNNEST([a.x, a.y]) AS v ORDER BY p, q",
      ),
    ] {
    assert_eq(checked_join_order(implicit), checked_join_order(explicit))
  }
}

///|
test "comma FROM joins retain the cross-join ceiling and refuse trailing outer joins" {
  let query = @query.parse_query(
    "SELECT l.x FROM t AS l, t AS r, t AS s",
    syntax_limits(),
  ).unwrap()
  assert_true(
    @query_program.compile(query, join_order_context(), {
      ..construction_limits(),
      max_join_output_rows: Some(7L),
    })
    is Err(UnsupportedJoin),
  )
  for side in ["RIGHT", "FULL"] {
    let text = "SELECT a.x FROM t AS a, t AS b " +
      side +
      " JOIN r AS c ON b.x = c.k"
    assert_true(@query.parse_query(text, syntax_limits()) is Err(_), msg=text)
  }
}
