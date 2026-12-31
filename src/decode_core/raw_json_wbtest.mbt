///|
test "raw physical JSON admission preserves text and exact budgets" {
  let span : @span.Span = {
    start_byte: 0,
    end_byte: 32,
    start_line: 1,
    end_line: 1,
    start_column: 1,
    end_column: 33,
    source_path: "<physical>",
  }
  let value = @json.parse("{\"x\":[\"e\\u0301\\r\\n\",null]}")
  let limits : Limits = {
    max_nodes: 4,
    max_depth: 2,
    max_string_bytes: 5,
    max_total_string_bytes: 6,
  }
  let cursor = admit_raw_json(value, span, limits).unwrap()
  assert_eq(admission_usage(cursor), {
    nodes: 4,
    depth: 2,
    largest_string_bytes: 5,
    total_string_bytes: 6,
  })
  let object = open_object(cursor).unwrap()
  let array = required(object, "x").unwrap()
  assert_eq(text(element_at(array, 0).unwrap()), Ok("e\u0301\r\n"))
  assert_true(is_null(element_at(array, 1).unwrap()))
  let cases : Array[(Limits, FixedArray[PathSegment])] = [
    ({ ..limits, max_nodes: 3, }, [@source.Key("x")]),
    ({ ..limits, max_depth: 1, }, [@source.Key("x")]),
    (
      { ..limits, max_total_string_bytes: 5, },
      [@source.Key("x"), @source.Index(0)],
    ),
  ]
  for (changed, expected_path) in cases {
    guard admit_raw_json(value, span, changed) is Err(issue) else {
      fail("expected raw JSON budget rejection")
    }
    assert_eq(issue.kind, BudgetExceeded)
    assert_eq(issue.path, expected_path)
    assert_eq(issue.span, span)
  }
}

///|
test "typing cursor budget preserves the first axis refusal and its original path" {
  let span : @span.Span = {
    start_byte: 0,
    end_byte: 25,
    start_line: 1,
    end_line: 1,
    start_column: 1,
    end_column: 26,
    source_path: "<typing>",
  }
  let source = admit_raw_json(@json.parse("{\"é\":[\"中\",\"x\"]}"), span, {
    max_nodes: 4,
    max_depth: 2,
    max_string_bytes: 10,
    max_total_string_bytes: 10,
  }).unwrap()
  let exact : TypingCursorBudget[Unit] = {
    limits: (),
    work: 4,
    nodes: 4,
    text: 6,
  }
  assert_true(exact.scan(source, 2) is Ok(_))
  assert_eq((exact.work, exact.nodes, exact.text), (0, 0, 0))
  for
    (work, nodes, text, depth, path) in [
      (3, 4, 6, 2, [@source.Key("é"), @source.Index(1)]),
      (4, 3, 6, 2, [@source.Key("é")]),
      (4, 4, 5, 2, [@source.Key("é"), @source.Index(1)]),
      (7, 4, 2, 2, [@source.Key("é"), @source.Index(0)]),
      (4, 4, 6, 1, [@source.Key("é")]),
      (4, 4, 1, 2, []),
    ] {
    let budget : TypingCursorBudget[Unit] = { limits: (), work, nodes, text, }
    guard budget.scan(source, depth) is Err(TypingCursorBudgetExceeded(cursor)) else {
      fail("expected the first typing budget refusal")
    }
    assert_eq(cursor_path(cursor), path)
    assert_eq(cursor_span(cursor), span)
  }
  let edges : TypingCursorBudget[Unit] = {
    limits: (),
    work: 7,
    nodes: 4,
    text: 6,
  }
  assert_true(edges.scan_charging_edges(source, 2) is Ok(_))
  assert_eq((edges.work, edges.nodes, edges.text), (0, 0, 0))
  for
    (work, text, path) in [
      (3, 6, [@source.Key("é")]),
      (6, 6, [@source.Key("é"), @source.Index(0)]),
      (7, 5, [@source.Key("é"), @source.Index(0)]),
      (7, 2, [@source.Key("é"), @source.Index(1)]),
    ] {
    let budget : TypingCursorBudget[Unit] = {
      limits: (),
      work,
      nodes: 4,
      text,
    }
    guard budget.scan_charging_edges(source, 2)
      is Err(TypingCursorBudgetExceeded(cursor)) else {
      fail("expected the first node and edge budget refusal")
    }
    assert_eq(cursor_path(cursor), path)
    assert_eq(cursor_span(cursor), span)
  }
}

///|
test "flat physical column admission matches generic raw JSON" {
  let span : @span.Span = {
    start_byte: 0,
    end_byte: 16,
    start_line: 1,
    end_line: 1,
    start_column: 1,
    end_column: 17,
    source_path: "<column>",
  }
  let values = match @json.parse("[\"é\",null,true,\"z\"]") {
    Array(values) => values
    _ => abort("invalid test column")
  }
  let limits : Limits = {
    max_nodes: 5,
    max_depth: 1,
    max_string_bytes: 2,
    max_total_string_bytes: 3,
  }
  let flat = admit_raw_scalar_column(values, span, limits).unwrap()
  let generic = admit_raw_json(Json::array(values), span, limits).unwrap()
  assert_eq(admission_usage(flat), admission_usage(generic))
  assert_eq(text(element_at(flat, 0).unwrap()), Ok("é"))
  assert_true(is_null(element_at(flat, 1).unwrap()))
  assert_eq(boolean(element_at(flat, 2).unwrap()), Ok(true))
  for
    changed in [
      { ..limits, max_nodes: 4, },
      { ..limits, max_depth: 0, },
      { ..limits, max_total_string_bytes: 2, },
    ] {
    let flat = admit_raw_scalar_column(values, span, changed).unwrap_err()
    let generic = admit_raw_json(Json::array(values), span, changed).unwrap_err()
    assert_eq(flat, generic)
  }
  let invalid = [@json.parse("1")]
  assert_eq(
    admit_raw_scalar_column(invalid, span, limits).unwrap_err().kind,
    WrongType,
  )
}
