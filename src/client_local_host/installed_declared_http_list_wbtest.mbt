///|
test "a declared HTTP list caps each request and projects the original rows and position" {
  let definition : @list.HttpListDefinition[Unit] = {
    registration: "directory",
    revision: "directory/0.1",
    resource_kind: "directory_entries",
    authentication: @http.rest_bearer_auth(),
    list: {
      resource: "entries",
      request: {
        path: "/v1/entries",
        operation: "directory:entries:list",
        fixed: [],
        size_arg: Some("page_size"),
        cursor_arg: Some("start_cursor"),
        size_first: false,
      },
      rows_at: Required(["entries"]),
      cursor: FlaggedToken(flag_at=["more"], token_at=["cursor"]),
      columns: [@list.column("id", StringType, ["id"], nullable=false)],
      unique_key: Some("id"),
      errors: Map([]),
      check_page: None,
      check_row: None,
    },
    max_page_size: 100,
    request_headers: [],
    response_headers: [],
  }
  let policy = installed_json_source_reader_policy(0, 0).unwrap()
  let limits = { ..policy.limits, page_rows: 2, page_size: 2, }
  let codec = installed_declared_http_list_codec(definition, (), limits, ["id"])
  let request = (codec.request)(Some("next e\u{0301}+東京"), 1L).unwrap()
  assert_eq(
    request.path,
    "/v1/entries?page_size=1&start_cursor=next%20e%CC%81%2B%E6%9D%B1%E4%BA%AC",
  )
  assert_true((codec.request)(None, 0L) is Err(InvalidResponse))
  let body =
    #| {"entries":[{"id":"one"}],"more":true,"cursor":"next"}
  guard (codec.consume)(request, { body: @utf8.encode(body), }, 1L)
    is Ok(Rows(page)) else {
    fail("The original response was not projected")
  }
  assert_eq(page.rows_wire, "[{\"id\":\"one\"}]")
  assert_eq(page.row_keys, ["one"])
  assert_eq(page.row_count, 1)
  assert_true(page.position is Cursor("next"))
  let end = b"{\"entries\":[],\"more\":false,\"cursor\":null}"
  guard (codec.consume)(request, { body: end, }, 1L) is Ok(Rows(last)) else {
    fail("The terminal empty page was not accepted")
  }
  assert_true(last.position is Done)
  assert_eq(last.row_count, 0)
  assert_true(
    (codec.consume)(request, { body: b"{}", }, 1L) is Err(InvalidResponse),
  )
}
