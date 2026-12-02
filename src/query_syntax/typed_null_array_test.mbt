///|
test "typed NULL ARRAY source retains original cast spans and shared int64 annotation" {
  for text in ["CAST(NULL AS ARRAY<INT64>)", "CAST(((NULL)) AS ARRAY<INT64>)"] {
    let parsed = @query_syntax.parse_expression(text, expression_limits()).unwrap()
    let root = @query_syntax.expression_node(
      parsed,
      @query_syntax.expression_root(parsed),
    ).unwrap()
    assert_eq(root.start, 0)
    assert_eq(root.end, text.length())
    assert_true(root.kind is Cast(_, @query_syntax.CastType::Array(Signed64)))
    assert_true(
      @query_syntax.parse_expression(text, {
        ..expression_limits(),
        max_work: @query_syntax.expression_work(parsed) - 1,
      })
      is Err(_),
    )
  }
  for text in ["ARRAY<INT64>[]", "ARRAY<INT64>[@value]"] {
    let parsed = @query_syntax.parse_expression(text, expression_limits()).unwrap()
    assert_true(
      kind(parsed, @query_syntax.expression_root(parsed))
      is ArrayConstructor(_, Some(Signed64)),
    )
  }
}

///|
test "typed NULL ARRAY syntax does not add recursive or unknown annotations" {
  for
    text in [
      "CAST(NULL AS ARRAY)", "CAST(NULL AS ARRAY<ARRAY<INT64>>)", "CAST(NULL AS ARRAY<UNKNOWN>)",
      "ARRAY<ARRAY<INT64>>[]",
    ] {
    assert_true(
      @query_syntax.parse_expression(text, expression_limits()) is Err(_),
      msg=text,
    )
  }
}
