///|
test "an installed REST decoder must return rows within the original UTF-8 and row limits" {
  let definition = fixture_declared_http_list()
  let policy = installed_json_source_reader_policy(0, 0).unwrap()
  let limits = {
    ..policy.limits,
    response_bytes: 64,
    page_rows: 2,
    page_size: 2,
  }
  let body =
    #|{"entries":[{"id":"one"}],"more":true,"cursor":"next"}
  let reply = accepted_list_fixture(@utf8.encode(body))
  let consume = (output : String?) => {
    let seen = []
    let codec = installed_declared_http_list_codec(
      definition,
      (),
      limits,
      ["id"],
      transform=Some(rows => {
        seen.push(rows)
        output
      }),
    )
    let request = (codec.request)(None, 2L).unwrap().unwrap()
    let result = (codec.consume)(request, reply, 2L)
    assert_eq(seen, ["[{\"id\":\"one\"}]"])
    result.map(value => value.projection)
  }
  let key = "é".repeat(26) + "x"
  let exact =
    $|[{"id":"\{key}"}]
  assert_eq(@utf8.encode(exact).length(), 64)
  guard consume(Some(exact)) is Ok(TypedRows(page)) else {
    fail("the exact UTF-8 limit must admit the decoded row")
  }
  assert_eq(page.row_keys, Some([key]))
  assert_true(page.position is Cursor("next"))
  // Trailing JSON whitespace is valid and still counts toward the byte limit.
  assert_true(consume(Some(exact + " ")) is Err(ResponseCapacity))
  let two =
    #|[{"id":"a"},{"id":"b"}]
  let three =
    #|[{"id":"a"},{"id":"b"},{"id":"c"}]
  assert_true(
    consume(Some(two)) is Ok(TypedRows({ row_keys: Some(["a", "b"]), .. })),
  )
  assert_true(consume(Some(three)) is Err(ResponseCapacity))
  assert_true(consume(None) is Err(InvalidResponse))
}
