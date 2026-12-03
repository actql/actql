///|
test "P2 dedupe roles preserve repeated fields and shorthand quotation" {
  let call = @query_syntax.parse_sga_call(
    "dedupe_events(by: [bucket, BUCKET], order_by: [{`event.id`: 'desc'}, {field: SCORE, DIR: 'asc', NULLS: 'first'}])",
    query_limits(),
  ).unwrap()
  assert_eq(
    call.arguments[0].1,
    ListValue([
      FieldReference([{ value: "bucket", quoted: false, }]),
      FieldReference([{ value: "BUCKET", quoted: false, }]),
    ]),
  )
  assert_eq(
    call.arguments[1].1,
    ListValue([
      FieldMapValue([
        ([{ value: "event.id", quoted: true, }], TextValue("desc")),
      ]),
      ObjectValue([
        ("field", FieldReference([{ value: "SCORE", quoted: false, }])),
        ("dir", TextValue("asc")),
        ("nulls", TextValue("first")),
      ]),
    ]),
  )
  assert_eq(
    @query_syntax.parse_sga_call(
      "dedupe_events(by: [], order_by: [{field: 'asc'}])",
      query_limits(),
    ).unwrap().arguments[1].1,
    ListValue([
      FieldMapValue([([{ value: "field", quoted: false, }], TextValue("asc"))]),
    ]),
  )
}

///|
test "P2 dedupe fields do not become literal Strings or bare direction enums" {
  for
    text in [
      "dedupe_events(by: ['bucket'], order_by: [{score: 'asc'}])", "dedupe_events(by: [], order_by: [{field: 'score', dir: 'asc', nulls: 'last'}])",
      "dedupe_events(by: [], order_by: [{score: asc}])", "dedupe_events(by: [], order_by: [{field: score, DIR: 'asc', dir: 'desc', nulls: 'last'}])",
    ] {
    assert_true(
      @query_syntax.parse_sga_call(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "P2 copied dedupe shorthand retains receiver scope without sharing paths" {
  let query = @query_syntax.parse_query(
    "FROM rows |> dedupe_events(by: [], order_by: [{r.score: 'asc'}])",
    query_limits(),
  ).unwrap()
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(call)) else {
    fail("Expected dedupe")
  }
  guard call.arguments[1].1 is ListValue([FieldMapValue([(path, _)])]) else {
    fail("Expected typed order field")
  }
  assert_eq(path, [
    { value: "r", quoted: false, },
    { value: "score", quoted: false, },
  ])
  path[0] = { value: "changed", quoted: false, }
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(original)) else {
    fail("Expected dedupe")
  }
  assert_eq(
    original.arguments[1].1,
    ListValue([
      FieldMapValue([
        (
          [{ value: "r", quoted: false, }, { value: "score", quoted: false, }],
          TextValue("asc"),
        ),
      ]),
    ]),
  )
}

///|
test "P2 dedupe nested argument scanning keeps the containing query budget" {
  let text = "dedupe_events(by: [], order_by: [{field: score, dir: 'asc', nulls: 'last'}])"
  assert_true(
    @query_syntax.parse_sga_call(text, {
      ..query_limits(),
      max_syntax_nodes: 2,
    })
    is Err(_),
  )
  assert_true(
    @query_syntax.parse_sga_call(text, { ..query_limits(), max_work: 2, })
    is Err(_),
  )
  let depth = query_limits().expression
  assert_true(
    @query_syntax.parse_sga_call(text, {
      ..query_limits(),
      expression: { ..depth, max_depth: 1, },
    })
    is Err(_),
  )
}

///|
test "P2 dedupe grouping snapshots do not share field paths" {
  let query = @query_syntax.parse_query(
    "FROM ev |> dedupe_events(by: [bucket], order_by: [{score: 'asc'}])",
    query_limits(),
  ).unwrap()
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(snapshot)) else {
    fail("Expected dedupe snapshot")
  }
  guard snapshot.arguments[0].1 is ListValue([FieldReference(path)]) else {
    fail("Expected grouping field")
  }
  path[0] = { value: "changed", quoted: false, }
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(original)) else {
    fail("Expected original dedupe")
  }
  assert_eq(
    original.arguments[0].1,
    ListValue([FieldReference([{ value: "bucket", quoted: false, }])]),
  )
}

///|
test "P2 dedupe explicit OrderKey snapshots do not share field paths" {
  let query = @query_syntax.parse_query(
    "FROM ev |> dedupe_events(by: [], order_by: [{field: score, dir: 'asc', nulls: 'last'}])",
    query_limits(),
  ).unwrap()
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(snapshot)) else {
    fail("Expected dedupe snapshot")
  }
  guard snapshot.arguments[1].1 is ListValue([ObjectValue(fields)]) else {
    fail("Expected explicit OrderKey")
  }
  guard fields[0].1 is FieldReference(path) else {
    fail("Expected order field")
  }
  path[0] = { value: "changed", quoted: false, }
  guard @query_syntax.operation_at(query, 0) is Some(GraphCall(original)) else {
    fail("Expected original dedupe")
  }
  assert_eq(
    original.arguments[1].1,
    ListValue([
      ObjectValue([
        ("field", FieldReference([{ value: "score", quoted: false, }])),
        ("dir", TextValue("asc")),
        ("nulls", TextValue("last")),
      ]),
    ]),
  )
}
