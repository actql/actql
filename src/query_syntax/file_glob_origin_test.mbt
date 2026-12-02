///|
test "file glob source evidence distinguishes escapes with equal decoded values" {
  // Decoded value alone cannot tell wildcard spelling from SQL escape spelling.
  let ordinary = @query_syntax.tokenize(
    "'a?.pdf' 'a\\?.pdf' 'a\\u003f.pdf'",
    limits(),
  ).unwrap()
  for index in 0..<3 {
    let token = @query_syntax.token_at(ordinary, index).unwrap()
    assert_eq(token.value, Text("a?.pdf"))
    let origin = token.string_origin.unwrap()
    assert_true(!origin.raw)
    assert_eq(origin.backslash, index != 0)
  }
  let raw = @query_syntax.tokenize("r'a\\?.pdf' R\"a\\?.pdf\"", limits()).unwrap()
  for index in 0..<2 {
    let token = @query_syntax.token_at(raw, index).unwrap()
    assert_eq(token.value, Text("a\\?.pdf"))
    let origin = token.string_origin.unwrap()
    assert_true(origin.raw)
    assert_true(origin.backslash)
  }
}

///|
test "file glob preserves source facts for every adjacent literal chunk" {
  let tokens = @query_syntax.tokenize(
    "r'a/' '*.pdf' r'\\?' '\\u0062'",
    limits(),
  ).unwrap()
  let expected = [(true, false), (false, false), (true, true), (false, true)]
  for index, pair in expected {
    let origin = @query_syntax.token_at(tokens, index).unwrap().string_origin.unwrap()
    assert_eq((origin.raw, origin.backslash), pair)
  }
  assert_true(@query_syntax.token_at(tokens, 4).unwrap().string_origin is None)
}

///|
test "file glob source facts cover triple literals without changing their values" {
  let tokens = @query_syntax.tokenize(
    "'''a\\?.pdf''' r'''a\\?.pdf'''",
    limits(),
  ).unwrap()
  assert_eq(@query_syntax.token_at(tokens, 0).unwrap().value, Text("a?.pdf"))
  assert_eq(@query_syntax.token_at(tokens, 1).unwrap().value, Text("a\\?.pdf"))
  for index in 0..<2 {
    let origin = @query_syntax.token_at(tokens, index).unwrap().string_origin.unwrap()
    assert_eq(origin.raw, index == 1)
    assert_true(origin.backslash)
  }
}

///|
test "file glob origin is absent for identifiers and parameters" {
  let tokens = @query_syntax.tokenize(
    "plain `quoted\\`name` @p @`escaped\\`p`",
    limits(),
  ).unwrap()
  for index in 0..<@query_syntax.token_count(tokens) {
    assert_true(
      @query_syntax.token_at(tokens, index).unwrap().string_origin is None,
    )
  }
}
