///|
test "STRING_AGG delimiter default preserves the following filter and order" {
  for
    source in [
      "SELECT STRING_AGG(name WHERE id > 0 ORDER BY id) AS names FROM records", "FROM records |> AGGREGATE STRING_AGG(name WHERE id > 0 ORDER BY id) AS names",
    ] {
    let query = @query_syntax.parse_query(source, query_limits()).unwrap()
    match @query_syntax.operation_at(query, 0) {
      Some(Group(_, projections, _)) => {
        let aggregate = projections[0].aggregate.unwrap()
        assert_eq(aggregate.delimiter, Some(","))
        assert_true(aggregate.filter is Some(_))
        assert_eq(aggregate.order_by.length(), 1)
      }
      _ => fail(source)
    }
  }
}

///|
test "STRING_AGG authored delimiters are not replaced by the default" {
  for (delimiter, expected) in [("''", ""), ("'|'", "|"), ("'\\n'", "\n")] {
    let query = @query_syntax.parse_query(
      "SELECT STRING_AGG(name, " +
      delimiter +
      " ORDER BY id) AS names FROM records",
      query_limits(),
    ).unwrap()
    match @query_syntax.operation_at(query, 0) {
      Some(Group(_, projections, _)) =>
        assert_eq(projections[0].aggregate.unwrap().delimiter, Some(expected))
      _ => fail("expected aggregate")
    }
  }
}

///|
test "STRING_AGG invalid explicit delimiters retain typed syntax refusal" {
  for
    source in [
      "SELECT STRING_AGG(name, 1 ORDER BY id) AS names FROM records", "SELECT STRING_AGG(name, @p ORDER BY id) AS names FROM records",
      "SELECT STRING_AGG(name, ORDER BY id) AS names FROM records", "SELECT STRING_AGG(name, 'a' || 'b' ORDER BY id) AS names FROM records",
    ] {
    match @query_syntax.parse_query(source, query_limits()) {
      Err({ issue: Syntax(reason), .. }) =>
        assert_eq(reason, "STRING_AGG delimiter must be literal")
      _ => fail(source)
    }
  }
}

///|
test "STRING_AGG delimiter chunks preserve decoded values and following clauses" {
  for
    (delimiter, expected) in [
      ("'' /* separated */ \"|\" ''''''", "|"),
      ("r'\\n' '\\r'", "\\n\r"),
      ("'e' '\\u0301'", "e\u0301"),
      ("'\\r' '\\n'", "\r\n"),
    ] {
    for prefix in ["SELECT ", "FROM records |> AGGREGATE "] {
      let suffix = if prefix == "SELECT " { " FROM records" } else { "" }
      let query = @query_syntax.parse_query(
        prefix +
        "STRING_AGG(name, " +
        delimiter +
        " WHERE id > 0 ORDER BY id) AS names" +
        suffix,
        query_limits(),
      ).unwrap()
      match @query_syntax.operation_at(query, 0) {
        Some(Group(_, projections, _)) => {
          let aggregate = projections[0].aggregate.unwrap()
          assert_eq(aggregate.delimiter, Some(expected))
          assert_true(aggregate.filter is Some(_))
          assert_eq(aggregate.order_by.length(), 1)
        }
        _ => fail("expected aggregate")
      }
    }
  }
}

///|
test "STRING_AGG delimiter chunks require separation and reject invalid escapes" {
  match
    @query_syntax.parse_query(
      "SELECT STRING_AGG(name, 'a'\"b\" ORDER BY id) AS names FROM records",
      query_limits(),
    ) {
    Err({ issue: Syntax(reason), .. }) =>
      assert_eq(reason, "Literal chunks require separation")
    _ => fail("unseparated delimiter chunks must be refused")
  }
  assert_true(
    @query_syntax.parse_query(
      "SELECT STRING_AGG(name, 'a' '\\400' ORDER BY id) AS names FROM records",
      query_limits(),
    )
    is Err({ issue: Lexical(InvalidEscape), .. }),
  )
}

///|
test "STRING_AGG grouped literal chunks preserve decoded bytes filter and local order" {
  for
    (delimiter, expected) in [
      ("(('|'))", "|"),
      ("('')", ""),
      ("((r'\\n' '\\r'))", "\\n\r"),
      ("('e' '\\u0301')", "e\u0301"),
    ] {
    for prefix in ["SELECT ", "FROM records |> AGGREGATE "] {
      let suffix = if prefix == "SELECT " { " FROM records" } else { "" }
      let query = @query_syntax.parse_query(
        prefix +
        "STRING_AGG(name, " +
        delimiter +
        " WHERE id > 0 ORDER BY id) AS names" +
        suffix,
        query_limits(),
      ).unwrap()
      match @query_syntax.operation_at(query, 0) {
        Some(Group(_, projections, _)) => {
          let call = projections[0].aggregate.unwrap()
          assert_eq(call.delimiter, Some(expected))
          assert_true(call.filter is Some(_))
          assert_eq(call.order_by.length(), 1)
        }
        _ => fail("grouping cannot replace aggregate filter or order")
      }
    }
  }
}

///|
test "STRING_AGG grouping cannot disguise nonliteral delimiters" {
  for value in ["((1))", "((@p))", "((NULL))", "(('a' || 'b'))"] {
    assert_true(
      @query_syntax.parse_query(
        "SELECT STRING_AGG(name, " +
        value +
        " ORDER BY id) AS names FROM records",
        query_limits(),
      )
      is Err({ issue: Syntax("STRING_AGG delimiter must be literal"), .. }),
      msg=value,
    )
  }
}
