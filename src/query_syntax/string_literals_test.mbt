///|
test "GoogleSQL quoted strings decode the same independent values" {
  let cases = [
    ("'abc'", "abc"),
    ("\"abc\"", "abc"),
    ("\"it's\"", "it's"),
    ("'Title: \"Boy\"'", "Title: \"Boy\""),
    ("'\\a\\b\\f\\n\\r\\t\\v'", "\u0007\u0008\u000c\n\r\t\u000b"),
    ("\"\\a\\b\\f\\n\\r\\t\\v\"", "\u0007\u0008\u000c\n\r\t\u000b"),
    ("'\\\\\\?\\\"\\'\\`'", "\\?\"'`"),
    ("\"\\\\\\?\\\"\\'\\`\"", "\\?\"'`"),
    ("'\\101\\x42\\X43\\u65e5\\U0001F600'", "ABC日😀"),
    ("\"\\101\\x42\\X43\\u65e5\\U0001F600\"", "ABC日😀"),
    ("'\\x41B\\1012'", "ABA2"),
    ("'\\000\\377'", "\u0000\u00ff"),
    ("\"tab\there\"", "tab\there"),
    ("'e\u0301'", "e\u0301"),
    ("\"e\\u0301\"", "e\u0301"),
    ("'\\r\\n'", "\r\n"),
  ]
  for (source, expected) in cases {
    let expression = @query_syntax.parse_expression(source, expression_limits()).unwrap()
    assert_eq(
      kind(expression, @query_syntax.expression_root(expression)),
      StringLiteral(expected),
    )
  }
}

///|
test "GoogleSQL octal escapes stop at 377 in every quoted STRING form" {
  // Independent scalar expectations from the pinned decoder contract, not
  // values produced by the lexer. The upper bound is U+00FF, not U+01FF.
  for quote in ["'", "\"", "'''", "\"\"\""] {
    for (escape, expected) in [("\\000", "\u0000"), ("\\377", "\u00ff")] {
      let source = quote + escape + quote
      let expression = @query_syntax.parse_expression(
        source,
        expression_limits(),
      ).unwrap()
      assert_eq(
        kind(expression, @query_syntax.expression_root(expression)),
        StringLiteral(expected),
      )
    }
    for escape in ["\\400", "\\777"] {
      assert_true(
        @query_syntax.tokenize(quote + escape + quote, limits())
        is Err({ issue: Lexical(InvalidEscape), .. }),
      )
      // Raw literals retain both the backslash and digits; they do not
      // apply the decoded escape range to their contents.
      let raw = @query_syntax.parse_expression(
        "r" + quote + escape + quote,
        expression_limits(),
      ).unwrap()
      assert_eq(
        kind(raw, @query_syntax.expression_root(raw)),
        StringLiteral(escape),
      )
    }
  }
}

///|
test "GoogleSQL strings are distinct from backtick identifiers and path names" {
  let quoted = @query_syntax.parse_expression("`ID`", expression_limits()).unwrap()
  assert_eq(
    kind(quoted, @query_syntax.expression_root(quoted)),
    Reference([{ value: "ID", quoted: true, }]),
  )
  let literal = @query_syntax.parse_expression("\"ID\"", expression_limits()).unwrap()
  assert_eq(
    kind(literal, @query_syntax.expression_root(literal)),
    StringLiteral("ID"),
  )
  for source in ["\"memory\".\"main\".\"records\"", "t.\"id\"", "b'bytes'"] {
    assert_true(
      @query_syntax.parse_expression(source, expression_limits()) is Err(_),
      msg=source,
    )
  }
}

///|
test "quoted string errors preserve lexical rejection and original spans" {
  for
    source in [
      "'\\x'", "'\\x4'", "'\\xGG'", "'\\12'", "'\\128'", "'\\8'", "'\\uD800'", "\"\\U00110000\"",
      "'\\/'", "\"raw\nline\"", "\"unfinished", "'unfinished\\",
    ] {
    assert_true(@query_syntax.tokenize(source, limits()) is Err(_), msg=source)
  }
  let expression = @query_syntax.parse_expression(
    "\r\n \"日\\x41😀\"",
    expression_limits(),
    source_path="quoted.sql",
  ).unwrap()
  let node = @query_syntax.expression_node(
    expression,
    @query_syntax.expression_root(expression),
  ).unwrap()
  assert_eq(node.kind, StringLiteral("日A😀"))
  assert_eq(node.start, 3)
  assert_eq(node.end, 16)
  let span = @origin.span(
    @query_syntax.expression_origin(
      expression,
      @query_syntax.expression_root(expression),
    ).unwrap(),
  )
  assert_eq(span.source_path, "quoted.sql")
  assert_eq(span.start_line, 2)
  assert_eq(span.start_column, 2)
}

///|
test "query string escape values do not carry a retired annotation profile" {
  for
    (source, expected) in [
      ("\"\\x66ield\"", "field"),
      ("\"\\146ield\"", "field"),
      ("\"\\?\"", "?"),
      ("\"\\a\"", "\u{07}"),
      ("\"tab\there\"", "tab\there"),
    ] {
    let tokens = @query_syntax.tokenize(source, limits()).unwrap()
    assert_eq(@query_syntax.token_at(tokens, 0).unwrap().value, Text(expected))
    let expression = @query_syntax.parse_expression(source, expression_limits()).unwrap()
    assert_eq(
      @query_syntax.expression_node(
        expression,
        @query_syntax.expression_root(expression),
      ).unwrap().kind,
      StringLiteral(expected),
    )
  }
}

///|
test "quoted strings charge decoded bytes and every escape step" {
  for source in ["'\\x41日\\U0001F600'", "\"\\101日\\U0001F600\""] {
    let tokens = @query_syntax.tokenize(source, limits()).unwrap()
    assert_eq(@query_syntax.usage(tokens, LiteralBytes), 8)
    let work = @query_syntax.usage(tokens, Work)
    assert_true(
      @query_syntax.tokenize(source, {
        ..limits(),
        max_literal_bytes: 8,
        max_work: work,
      })
      is Ok(_),
    )
    assert_true(
      @query_syntax.tokenize(source, { ..limits(), max_literal_bytes: 7, })
      is Err({ issue: Limit(LiteralBytes), .. }),
    )
    assert_true(
      @query_syntax.tokenize(source, { ..limits(), max_work: work - 1, })
      is Err({ issue: Limit(Work), .. }),
    )
  }
}
