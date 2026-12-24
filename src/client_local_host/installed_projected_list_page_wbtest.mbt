///|
test "a projected query retains the original child path and selected rows" {
  let fixed = fixture_declared_http_list().list
  let list = {
    ..fixed,
    request: { ..fixed.request, fixed: [("q", "find title")], },
    columns: fixed.columns + [@list.column("title", StringType, ["title"])],
  }
  let base = installed_json_source_reader_policy(0, 0).unwrap().limits
  let read : InstalledProjectedHttpRead = {
    columns: ["title"],
    column_contract: _ => Some(@contract.primitive(StringType, nullable=true)),
    limits: { ..base, target_bytes: 64, },
    content: Map([]),
    max_requests: 3,
    max_request_bytes: 1024,
    max_rows: 2,
  }
  let describe = { operation: "describe", path: "/v1/describe", body: b"", }
  let descriptions = Ref(0)
  let codec = prepared_http_list_codec(read, {
    request: describe,
    prepare: response => {
      if response.body() != b"original description" {
        return Err(InvalidResponse)
      }
      descriptions.val += 1
      Ok(list)
    },
  })
  let metadata = (codec.request)(None, 2L).unwrap().unwrap()
  assert_eq(metadata.path, describe.path)
  assert_true(
    (codec.consume)(
      metadata,
      accepted_list_fixture(b"original description"),
      2L,
    )
    is Ok(Observation),
  )
  let initial = (codec.request)(None, 2L).unwrap().unwrap()
  assert_eq(initial.path, "/v1/entries?q=find%20title")
  let original =
    #|{"entries":[{"id":"one","title":"visible"}],"more":true,"cursor":"/v1/entries/child%2B?x=%2b"}
  guard (codec.consume)(
      initial,
      accepted_list_fixture(@utf8.encode(original)),
      2L,
    )
    is Ok(Rows({ rows_wire, row_keys, position: Cursor(locator), .. })) else {
    fail("The original data page was not projected")
  }
  assert_eq(rows_wire, "[{\"title\":\"visible\"}]")
  assert_eq(row_keys, ["one"])
  let next = (codec.request)(Some(locator), 1L).unwrap().unwrap()
  assert_eq(next.path, "/v1/entries/child%2B?x=%2b")
  assert_eq(next.operation, initial.operation)
  assert_eq(descriptions.val, 1)
  let short = {
    ..read,
    limits: { ..read.limits, target_bytes: next.path.length() - 1, },
  }
  assert_true(
    short.declared_query_request(list.request, Some(locator))
    is Err(InvalidResponse),
  )
}
