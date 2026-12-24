///|
test "a projected query retains the original child path and selected rows" {
  let fixed = fixture_declared_http_list().list
  let list = {
    ..fixed,
    request: { ..fixed.request, fixed: [("q", "find title")], },
    columns: fixed.columns + [@list.column("title", StringType, ["title"])],
  }
  let limits = {
    ..installed_json_source_reader_policy(0, 0).unwrap().limits,
    target_bytes: 64,
  }
  let read : InstalledProjectedHttpRead = {
    columns: ["title"],
    column_contract: _ => Some(@contract.primitive(StringType, nullable=true)),
    limits,
    bounds: installed_projected_read_bounds(limits, 1024),
  }
  let describe = { operation: "describe", path: "/v1/describe", body: b"", }
  let descriptions = Ref(0)
  let metadata_bounds : Ref[@source.ParseLimits?] = Ref(None)
  let codec = prepared_http_list_codec(read, {
    request: describe,
    prepare: (response, bounds) => {
      if response.body() != b"original description" {
        return Err(InvalidResponse)
      }
      metadata_bounds.val = Some(bounds)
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
  assert_eq(
    metadata_bounds.val,
    Some({
      max_input_bytes: limits.response_bytes,
      max_nodes: limits.response_nodes,
      max_depth: limits.response_depth,
    }),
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
  let empty = accepted_list_fixture(
    b"{\"entries\":[],\"more\":false,\"cursor\":null}",
  )
  guard (codec.consume)(next, empty, 1L)
    is Ok(Rows({ rows_wire: "[]", row_count: 0, row_keys, position: Done, })) else {
    fail("the terminal empty page must retain an empty result")
  }
  assert_eq(row_keys, [])
}
