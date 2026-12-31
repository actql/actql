///|
test "nested WITH declarations preserve lexical visibility and range spelling" {
  for
    text in [
      "WITH chosen AS (WITH hidden AS (SELECT a FROM left_rows) SELECT hidden.a FROM hidden) SELECT chosen.a FROM chosen",
      "WITH base AS (SELECT a FROM left_rows), chosen AS (WITH base AS (SELECT a FROM base WHERE a > 0) SELECT base.a FROM base) SELECT a FROM chosen UNION ALL SELECT a FROM base",
      "SELECT chosen.a FROM (WITH hidden AS (SELECT a FROM left_rows) SELECT hidden.a FROM hidden) AS chosen",
      "WITH chosen AS (WITH `Hidden` AS (SELECT a FROM left_rows) SELECT `Hidden`.a FROM `Hidden`) SELECT a FROM chosen",
      "WITH `Chosen` AS (SELECT a FROM left_rows) SELECT chosen.a FROM chosen", "WITH chosen AS (WITH `Hidden` AS (SELECT a FROM left_rows) SELECT hidden.a FROM hidden) SELECT a FROM chosen",
    ] {
    let program = match
      @query_program.compile(
        @query.parse_query(text, syntax_limits()).unwrap(),
        set_context(),
        construction_limits(),
      ) {
      Ok(program) => program
      Err(_) => fail(text)
    }
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      _ => fail(text)
    }
  }
}

///|
test "hoisted nested WITH producers do not escape their authored scope" {
  for
    text in [
      "WITH chosen AS (WITH hidden AS (SELECT a FROM left_rows) SELECT a FROM hidden) SELECT a FROM chosen UNION ALL SELECT a FROM hidden",
      "SELECT a FROM (WITH hidden AS (SELECT a FROM left_rows) SELECT a FROM hidden) AS chosen UNION ALL SELECT a FROM hidden",
      "WITH chosen AS (WITH hidden AS (SELECT a FROM later), later AS (SELECT a FROM left_rows) SELECT a FROM hidden) SELECT a FROM chosen",
      "WITH chosen AS (WITH hidden AS (SELECT a FROM hidden) SELECT a FROM hidden) SELECT a FROM chosen",
      "WITH chosen AS (WITH hidden AS (SELECT a FROM left_rows), HIDDEN AS (SELECT a FROM left_rows) SELECT a FROM hidden) SELECT a FROM chosen",
      "WITH chosen AS (WITH `Hidden` AS (SELECT a FROM left_rows), hidden AS (SELECT a FROM left_rows) SELECT a FROM hidden) SELECT a FROM chosen",
    ] {
    let result = @query.parse_query(text, syntax_limits()).map(query => {
      @query_program.compile(query, set_context(), construction_limits())
    })
    assert_true(result is Err(_) || result is Ok(Err(_)), msg=text)
  }
}

///|
test "derived SQL and Pipe sources have the same independent checked Program" {
  // The derived producer stays in the existing pipeline; binding adds no
  // Stage boundary. Its original Values and predicate occur once.
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.sql_set","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"a":{"type":"number","nullable":true},"b":{"type":"string","nullable":false}},"rows":[{"a":1,"b":"x"},{"a":1,"b":"x"},{"a":2,"b":"y"},{"a":null,"b":"n"}]},"as":"aql_script_seed_3"},{"from":"aql_script_seed_3","filter":{"gt":[{"field":"a"},{"literal":0}]}},{"select":["a","b"],"as":"aql_script_cte_2"},{"from":"aql_script_cte_2","select":["b","a"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["b","a"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  for
    text in [
      "SELECT b, a FROM (SELECT a, b FROM left_rows WHERE a > 0) AS chosen", "SELECT b, a FROM (FROM left_rows |> WHERE a > 0 |> SELECT a, b) AS chosen",
      "FROM (FROM left_rows |> WHERE a > 0 |> SELECT a, b) AS chosen |> SELECT b, a",
    ] {
    let program = @query_program.compile(
      @query.parse_query(text, syntax_limits()).unwrap(),
      set_context(),
      construction_limits(),
    ).unwrap()
    assert_eq(semantic(program), semantic(expected))
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      NeedsInputs(_) => fail("derived Values source is closed")
      Rejected(diagnostic) => raise @check.diagnostic_cause(diagnostic)
    }
  }
}

///|
test "derived Pipe projection exposes only its output scope" {
  for
    text in [
      "SELECT a FROM (SELECT a FROM left_rows |> WHERE a > 0) AS chosen", "SELECT chosen.a FROM (FROM left_rows |> SELECT a |> WHERE a > 0) AS chosen",
    ] {
    let program = @query_program.compile(
      @query.parse_query(text, syntax_limits()).unwrap(),
      set_context(),
      construction_limits(),
    ).unwrap()
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      _ => fail(text)
    }
  }
  for
    text in [
      "SELECT chosen.b FROM (FROM left_rows |> SELECT a) AS chosen", "SELECT left_rows.a FROM (FROM left_rows |> SELECT a) AS chosen",
      "SELECT chosen.a FROM (FROM left_rows AS old |> AS fresh |> SELECT old.a) AS chosen",
    ] {
    assert_true(
      @query_program.compile(
        @query.parse_query(text, syntax_limits()).unwrap(),
        set_context(),
        construction_limits(),
      )
      is Err(_),
      msg=text,
    )
  }
}

///|
test "derived captured Pipe binds one retained source producer" {
  // Independently authored from the captured Stage Result contract. The
  // derived relation refers to the capture; it has no second external input.
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.query_pair","stages":[{"id":"capture","inputs":{"orders":{"carrier":"relation","schema":{"id":{"type":"string","nullable":false},"customer_id":{"type":"string","nullable":false},"status":{"type":"string","nullable":false},"amount":{"type":"number","nullable":false}},"primary_key":["id"]}},"steps":[{"from":"orders","filter":{"gt":[{"field":"amount"},{"literal":10}]}},{"select":["id","customer_id","status","amount"],"as":"aql_capture_0"}],"results":{"source":{"from":"aql_capture_0","fields":["id","customer_id","status","amount"]}}},{"id":"main","inputs":{"orders":{"result":{"stage":"capture","result":"source"}}},"steps":[{"from":"orders","select":["id","customer_id","status","amount"],"as":"aql_script_cte_1"},{"from":"aql_script_cte_1","select":["id"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  let context = { ..fixture_context(), captured_stage: Some("capture"), }
  for
    text in [
      "SELECT id FROM (FROM orders |> WHERE amount > 10) AS chosen", "FROM (FROM orders |> WHERE amount > 10) AS chosen |> SELECT id",
    ] {
    let program = @query_program.compile(
      @query.parse_query(text, syntax_limits()).unwrap(),
      context,
      construction_limits(),
    ).unwrap()
    assert_eq(semantic(program), semantic(expected))
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      _ => fail("derived input must share the single checked capture")
    }
  }
}

///|
test "query-expression composition uses the existing checked set and CTE owners" {
  for
    text in [
      "(SELECT a FROM left_rows)", "((SELECT a FROM left_rows)) |> WHERE a > 0 |> SELECT a",
      "WITH chosen AS (SELECT a FROM left_rows UNION ALL SELECT c FROM right_rows) SELECT a FROM chosen",
      "SELECT a FROM (SELECT a FROM left_rows UNION ALL SELECT c FROM right_rows) AS chosen",
      "(SELECT a FROM left_rows UNION ALL SELECT c FROM right_rows) |> WHERE a > 0 |> SELECT a",
      "SELECT a FROM left_rows UNION ALL (SELECT c FROM right_rows ORDER BY c LIMIT 1)",
      "SELECT a FROM left_rows UNION ALL (SELECT c FROM right_rows INTERSECT DISTINCT SELECT a FROM left_rows)",
      "FROM left_rows |> SELECT a |> UNION ALL (FROM right_rows |> SELECT c) |> WHERE a > 0 |> SELECT a",
      "WITH base AS (SELECT a FROM left_rows) SELECT a FROM base UNION ALL SELECT a FROM base",
      "WITH base AS (SELECT a FROM left_rows), combined AS (SELECT a FROM base UNION ALL SELECT a FROM base) SELECT a FROM combined",
      "WITH base AS (SELECT a FROM left_rows) SELECT a FROM base UNION ALL SELECT c FROM right_rows",
    ] {
    let program = match
      @query_program.compile(
        @query.parse_query(text, syntax_limits()).unwrap(),
        set_context(),
        construction_limits(),
      ) {
      Ok(program) => program
      Err(_) => fail(text)
    }
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      NeedsInputs(_) => fail(text)
      Rejected(diagnostic) => raise @check.diagnostic_cause(diagnostic)
    }
  }
}

///|
test "captured set CTE preserves differing filters after one source capture" {
  let context = { ..fixture_context(), captured_stage: Some("capture"), }
  for
    text in [
      "WITH chosen AS (SELECT id FROM orders WHERE amount > 10 UNION ALL SELECT id FROM orders WHERE amount < 5) SELECT id FROM chosen",
      "(SELECT id FROM orders WHERE amount > 10 UNION ALL SELECT id FROM orders WHERE amount < 5) |> SELECT id",
      "WITH large AS (SELECT id FROM orders WHERE amount > 10), small AS (SELECT id FROM orders WHERE amount < 5) SELECT id FROM large UNION ALL SELECT id FROM small",
    ] {
    let program = match
      @query_program.compile(
        @query.parse_query(text, syntax_limits()).unwrap(),
        context,
        construction_limits(),
      ) {
      Ok(program) => program
      Err(_) => fail(text)
    }
    let wire = semantic(program)
    // Independent obligations: broad capture, both retained branch filters,
    // and exactly one external declaration; no predicate from the first arm
    // may remove rows needed by the other arm before capture.
    assert_false(wire.contains("\"filter\":{\"literal\":true}"))
    assert_true(
      wire.contains(
        "\"from\":\"orders\",\"select\":[\"id\",\"customer_id\",\"status\",\"amount\"]",
      ),
    )
    assert_true(
      wire.contains("\"gt\":[{\"field\":\"amount\"},{\"literal\":10}]"),
    )
    assert_true(
      wire.contains("\"lt\":[{\"field\":\"amount\"},{\"literal\":5}]"),
    )
    assert_eq(wire.split("\"carrier\":\"relation\"").count(), 2)
    match
      @check.check_parsed(program, check_environment(), None, check_limits()) {
      Checked(_) => ()
      _ => fail(text)
    }
  }
}

///|
test "SQL sets capture distinct Sources once in first use order" {
  let base = fixture_context()
  let labels = {
    ..base.inputs[0],
    name: "labels",
    relation: [{ value: "labels", quoted: false, }],
  }
  let context = {
    ..base,
    captured_stage: Some("capture"),
    inputs: [base.inputs[0], labels],
  }
  for
    text in [
      "SELECT id FROM orders UNION ALL SELECT id FROM labels UNION ALL SELECT id FROM orders",
      "SELECT id FROM orders WHERE amount > 10 UNION ALL SELECT id FROM labels",
      "SELECT id FROM orders INTERSECT DISTINCT SELECT id FROM labels", "SELECT id FROM orders EXCEPT DISTINCT SELECT id FROM labels",
      "SELECT id, status FROM orders INNER UNION ALL BY NAME SELECT id FROM labels",
    ] {
    let program = @query_program.compile(
      @query.parse_query(text, syntax_limits()).unwrap(),
      context,
      construction_limits(),
    ).unwrap()
    let stages = @program.stages(program)
    assert_eq(
      @program.stage_input_declaration_name_at(stages[0], 0),
      Some("orders"),
    )
    assert_eq(
      @program.stage_input_declaration_name_at(stages[1], 0),
      Some("labels"),
    )
    assert_eq(semantic(program).split("\"carrier\":\"relation\"").count(), 3)
    assert_true(
      @check.check_parsed(program, check_environment(), None, check_limits())
      is Checked(_),
      msg=text,
    )
  }
}

///|
test "set composition does not leak source scopes or accept forward dependencies" {
  for
    text in [
      "(SELECT a FROM left_rows) |> SELECT left_rows.a", "SELECT a FROM left_rows UNION ALL SELECT c FROM right_rows |> SELECT b",
      "WITH chosen AS (SELECT a FROM left_rows UNION ALL SELECT a FROM later), later AS (SELECT a FROM left_rows) SELECT a FROM chosen",
      "WITH chosen AS (SELECT a FROM left_rows UNION ALL SELECT a FROM chosen) SELECT a FROM chosen",
    ] {
    assert_true(
      @query_program.compile(
        @query.parse_query(text, syntax_limits()).unwrap(),
        set_context(),
        construction_limits(),
      )
      is Err(_),
      msg=text,
    )
  }
}

///|
test "captured set CTE matches an independently authored Program" {
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.query_pair","stages":[{"id":"capture","inputs":{"orders":{"carrier":"relation","schema":{"id":{"type":"string","nullable":false},"customer_id":{"type":"string","nullable":false},"status":{"type":"string","nullable":false},"amount":{"type":"number","nullable":false}},"primary_key":["id"]}},"steps":[{"from":"orders","select":["id","customer_id","status","amount"],"as":"aql_capture_0"}],"results":{"source":{"from":"aql_capture_0","fields":["id","customer_id","status","amount"]}}},{"id":"main","inputs":{"orders":{"result":{"stage":"capture","result":"source"}}},"steps":[{"from":"orders","filter":{"gt":[{"field":"amount"},{"literal":10}]}},{"select":["id"],"as":"aql_data_set_term_2"},{"from":"orders","filter":{"lt":[{"field":"amount"},{"literal":5}]}},{"select":["id"],"as":"aql_data_set_term_3"},{"from":"aql_data_set_term_2","append":{"with":"aql_data_set_term_3"},"as":"aql_script_cte_1"},{"from":"aql_script_cte_1","select":["id"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  let query = @query.parse_query(
    "WITH chosen AS (SELECT id FROM orders WHERE amount > 10 UNION ALL SELECT id FROM orders WHERE amount < 5) SELECT id FROM chosen",
    syntax_limits(),
  ).unwrap()
  let program = @query_program.compile(
    query,
    { ..fixture_context(), captured_stage: Some("capture"), },
    construction_limits(),
  ).unwrap()
  assert_eq(semantic(program), semantic(expected))
}
