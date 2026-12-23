///|
let notion_profile_fixture : String =
  #| {"version":"actql-installed-notion-source/0.1","connectorId":"workspace","siteProfilePath":"/fixture/notion-site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":8192,"maxTotalResponseBytes":24576,"maxNodes":512,"maxDepth":16,"maxRows":2,"maxTotalRows":3,"maxPages":4,"pageSize":2,"maxCursorBytes":128,"maxIdentityBytes":128,"maxTargetBytes":1024,"maxValueNodes":100,"maxValueTextBytes":4096,"maxRowsWireBytes":8192,"maxRowsWireNodes":200,"maxRowsWireDepth":8,"maxDeclarationBytes":4096,"maxDeclarationNodes":1000,"maxSecretBytes":128,"maxCaBytes":16384}}

///|
let notion_site_fixture : String =
  #| {"version":"actql-installed-notion-site/0.1","apiOrigin":"https://notion.example.invalid","credentialAuthorityId":"fixture","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/fixture/key","credentialSecretPath":"/fixture/secret","environment":"test","journalRoot":"/fixture/journal","namespaceId":"notion-read","siteGeneration":1,"siteKey":"notion-users"}

///|
fn notion_read_fixture(wire : String) -> @decode.Cursor {
  let document = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 128,
    max_depth: 16,
  }).unwrap()
  @decode.admit(document, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
test "Notion admits bounded installed users and issues the original version and cursor" {
  let input = notion_read_fixture(notion_profile_fixture)
  let site = notion_read_fixture(notion_site_fixture)
  let original = admit_notion_source_definition(input, site).unwrap()
  assert_eq(original.operations.length(), 1)
  assert_eq(original.operations[0].name, "notion:users:list")
  assert_true(original.operations[0].route is FixedPath("/v1/users", ExactPath))
  assert_eq(original.bounds.max_rows, 3)
  assert_eq(original.bounds.max_pages, 4)
  let codec = notion_user_list_codec(
    read_notion_source_profile(input).unwrap(),
    ["id", "email"],
  )
  let request = (codec.request)(Some("next e\u{0301}+東京"), 1L).unwrap()
  assert_eq(
    request.path,
    "/v1/users?page_size=1&start_cursor=next%20e%CC%81%2B%E6%9D%B1%E4%BA%AC",
  )
  assert_eq(original.operations[0].request_headers, request.headers)
  assert_eq(original.operations[0].response_headers, [])
  assert_true(original.operations[0].retry is RetryAfter)
  assert_eq(request.headers, [
    ("accept", "application/json"),
    ("notion-version", "2026-03-11"),
  ])
  assert_true((codec.request)(None, 0L) is Err(InvalidResponse))
  let body =
    #| {"object":"list","type":"user","user":{},"results":[{"object":"user","id":"one","type":"person","person":{"email":"user@example.invalid"}}],"has_more":false,"next_cursor":null}
  let response : @http.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: @utf8.encode(body),
  }
  guard (codec.consume)(request, response, 1L) is Ok(Rows(page)) else {
    fail("Notion users response was not projected")
  }
  assert_eq(page.row_keys, ["one"])
  assert_eq(page.row_count, 1)
  assert_true(page.position is Done)
  let continued =
    #| {"object":"list","type":"user","user":{},"results":[],"has_more":true,"next_cursor":"next é+東京"}
  guard (codec.consume)(
      request,
      { ..response, body: @utf8.encode(continued), },
      1L,
    )
    is Ok(Rows(page)) else {
    fail("Notion continuation was not projected")
  }
  assert_true(page.position is Cursor("next e\u{0301}+東京"))
  assert_eq(page.row_count, 0)
  assert_true(
    (codec.consume)(request, { ..response, accepted: false, status: 403, }, 1L)
    is Err(HttpStatus(403)),
  )
  assert_true(
    (codec.consume)(request, { ..response, body: b"{}", }, 1L)
    is Err(InvalidResponse),
  )
}
