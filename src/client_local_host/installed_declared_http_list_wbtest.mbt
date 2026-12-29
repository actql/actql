///|
fn accepted_list_fixture(
  body : Bytes,
  followup_key~ : String? = None,
) -> InstalledHttpSourceAcceptedReply {
  {
    receipt: {
      response: { accepted: true, status: 200, headers: [], body, },
      use_cid: "fixture",
    },
    followup_key,
    decoded_body: None,
    fund_workspace: _ => true,
    remaining_requests: 1,
    received_bytes: body.length().to_int64(),
    received_responses: 1,
    largest_received_body: body.length(),
  }
}

///|
fn fixture_declared_http_list() -> @list.HttpListDefinition[Unit] {
  {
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
      },
      rows_at: Required(["entries"]),
      cursor: FlaggedToken(flag_at=["more"], token_at=["cursor"]),
      columns: [@list.column("id", StringType, ["id"], nullable=false)],
      unique_key: Some("id"),
      errors: Map([]),
      envelope_fields: None,
      check_page: None,
      check_row: None,
    },
    max_page_size: Some(100),
    request_headers: [],
    response_headers: [],
  }
}

///|
test "a declared HTTP list caps each request and projects the original rows and position" {
  let definition = fixture_declared_http_list()
  let definition = {
    ..definition,
    list: {
      ..definition.list,
      request: { ..definition.list.request, fixed: [("fixed", "é東京")], },
    },
  }
  let policy = installed_json_source_reader_policy(0, 0).unwrap()
  let limits = { ..policy.limits, page_rows: 2, page_size: 2, }
  let codec = installed_declared_http_list_codec(definition, (), limits, ["id"])
  let cursor = Some("next e\u{0301}+東京")
  let request = (codec.request)(cursor, 1L).unwrap().unwrap()
  assert_eq(
    request.path,
    "/v1/entries?fixed=e%CC%81%E6%9D%B1%E4%BA%AC&page_size=1&start_cursor=next%20e%CC%81%2B%E6%9D%B1%E4%BA%AC",
  )
  assert_eq(request.body, b"")
  let target_bytes = request.path.length()
  let exact = installed_declared_http_list_codec(
    definition,
    (),
    { ..limits, target_bytes, },
    ["id"],
  )
  assert_eq((exact.request)(cursor, 1L).unwrap().unwrap().path, request.path)
  let short = installed_declared_http_list_codec(
    definition,
    (),
    { ..limits, target_bytes: target_bytes - 1, },
    ["id"],
  )
  assert_true((short.request)(cursor, 1L) is Err(InvalidResponse))
  assert_true((codec.request)(None, 0L) is Err(InvalidResponse))
  let body =
    #| {"entries":[{"id":"one"}],"more":true,"cursor":"next"}
  guard (codec.consume)(request, accepted_list_fixture(@utf8.encode(body)), 1L).map(result => {
        result.projection
      },
    )
    is Ok(TypedRows(page)) else {
    fail("The original response was not projected")
  }
  assert_eq(page.columns, ["id"])
  assert_eq(page.row_keys, Some(["one"]))
  assert_eq(page.rows.length(), 1)
  assert_true(page.rows[0][0].value is @admitted.Text("one"))
  assert_true(page.position is Cursor("next"))
  let end = b"{\"entries\":[],\"more\":false,\"cursor\":null}"
  guard (codec.consume)(request, accepted_list_fixture(end), 1L).map(result => {
      result.projection
    })
    is Ok(TypedRows(last)) else {
    fail("The terminal empty page was not accepted")
  }
  assert_true(last.position is Done)
  assert_true(last.rows.is_empty())
  assert_true(
    (codec.consume)(request, accepted_list_fixture(b"{}"), 1L).map(result => {
      result.projection
    })
    is Err(InvalidResponse),
  )
}

///|
test "a declared HTTP list names exact child requests and binds each body to its original key" {
  let definition = fixture_declared_http_list()
  let followup : @list.HttpDetailRead = {
    request_operation: "directory:entries:get",
    request_query: [
      ("format", "metadata"),
      ("header", "Subject"),
      ("header", "Date"),
    ],
    key_field: "id",
    columns: [
      ("id", @contract.primitive(StringType, nullable=false)),
      ("subject", @contract.primitive(StringType, nullable=false)),
    ],
    project: (root, key) => {
      guard @decode.nonempty_text_field(root, "subject") is Some(subject) else {
        return Err(InvalidResponse)
      }
      Ok([
        @admitted.text_value(key, 32).unwrap(),
        @admitted.text_value(subject, 32).unwrap(),
      ])
    },
  }
  let policy = installed_json_source_reader_policy(2, 0).unwrap()
  let limits = { ..policy.limits, page_rows: 1, page_size: 2, }
  let unaccounted = installed_declared_http_list_codec(
    definition,
    (),
    limits,
    ["id", "subject"],
    followup=Some(followup),
  )
  let codec = account_installed_declared_http_list(
    unaccounted,
    definition,
    limits,
    2,
    0,
    Some(followup),
  ).unwrap()
  let request = (codec.request)(None, 2L).unwrap().unwrap()
  assert_eq(request.operation, "directory:entries:list")
  let body =
    #|{"entries":[{"id":"a/+"},{"id":"b"}],"more":true,"cursor":"next/+ ="}
  let reply = accepted_list_fixture(@utf8.encode(body))
  let quoted = codec.response_capacity.unwrap()(request, reply).unwrap()
  assert_true(quoted.retained_bytes > 0L)
  guard (codec.consume)(request, reply, 2L).map(result => result.projection)
    is Ok(Followups(children, Cursor(cursor))) else {
    fail("Expected the dependent requests and exact cursor")
  }
  assert_eq(children.length(), 2)
  assert_eq(children[0].key, "a/+")
  assert_eq(children[1].key, "b")
  assert_eq(
    (codec.request)(Some(cursor), 0L).unwrap().unwrap().path,
    "/v1/entries?page_size=2&start_cursor=next%2F%2B%20%3D",
  )
  assert_eq(
    children[0].request.path,
    "/v1/entries/a%2F%2B?format=metadata&header=Subject&header=Date",
  )
  assert_true(
    (codec.consume)(request, reply, 1L).map(result => result.projection)
    is Err(ResponseCapacity),
  )
  let empty = accepted_list_fixture(
    b"{\"entries\":[],\"more\":false,\"cursor\":null}",
  )
  guard (codec.consume)(request, empty, 0L).map(result => result.projection)
    is Ok(Followups(last, Done)) else {
    fail("A final empty page must remain admissible after the last child row")
  }
  assert_true(last.is_empty())
  assert_true(
    (codec.consume)(request, reply, 0L).map(result => result.projection)
    is Err(ResponseCapacity),
  )
  let body =
    #|{"id":"a/+","subject":"Original é"}
  let reply = accepted_list_fixture(
    @utf8.encode(body),
    followup_key=Some(children[0].key),
  )
  guard (codec.consume)(children[0].request, reply, 2L).map(result => {
      result.projection
    })
    is Ok(Rows(page)) else {
    fail("Expected the selected child row")
  }
  assert_eq(page.row_keys, Some(["a/+"]))
  assert_eq(page.rows_wire, "[{\"id\":\"a/+\",\"subject\":\"Original é\"}]")
  assert_true(
    (codec.consume)(
      children[1].request,
      { ..reply, followup_key: Some(children[1].key), },
      2L,
    ).map(result => result.projection)
    is Err(InvalidResponse),
  )
}

///|
test "declared provider page sizes and duplicate identities apply to both cursor forms" {
  let limits = {
    ..installed_json_source_reader_policy(0, 0).unwrap().limits,
    page_rows: 2,
    page_size: 2,
  }
  let definition = fixture_declared_http_list()
  let two = b"{\"entries\":[{\"id\":\"one\"},{\"id\":\"two\"}],\"more\":false,\"cursor\":null}"
  let duplicate = b"{\"entries\":[{\"id\":\"one\"},{\"id\":\"one\"}],\"more\":false,\"cursor\":null}"
  let forms : Array[@list.CursorSpec] = [
    FlaggedToken(flag_at=["more"], token_at=["cursor"]),
    TokenAt(["cursor"]),
  ]
  for cursor in forms {
    let definition = { ..definition, list: { ..definition.list, cursor, }, }
    assert_true(
      installed_declared_http_list_page(
        definition.list,
        (),
        limits,
        ["id"],
        two,
        provider_page_limit=Some(1),
      )
      is Err(InvalidResponse),
    )
    let definition = { ..definition, max_page_size: None, }
    assert_true(
      installed_declared_http_list_page(
        definition.list,
        (),
        limits,
        ["id"],
        two,
      )
      is Ok(_),
    )
    assert_true(
      installed_declared_http_list_page(
        definition.list,
        (),
        limits,
        ["id"],
        duplicate,
      )
      is Err(DuplicateIdentity),
    )
  }
}

///|
test "omitted HTTP Source limits accept more than one page of materialized rows" {
  let profile = installed_http_source_profile(http_source_site_fixture("1", ""))
  let size = profile.dimensions.unwrap()
  let definition = fixture_declared_http_list()
  let limits = installed_declared_http_list_limits(
    profile,
    size,
    definition.max_page_size,
    false,
    false,
  ).unwrap()
  assert_eq(limits.page_size, 100)
  assert_true(limits.max_rows > 101)
  let codec = account_installed_declared_http_list(
    installed_declared_http_list_codec(definition, (), limits, ["id"]),
    definition,
    limits,
    1,
    size.request_bytes,
    None,
  ).unwrap()
  let initial = (codec.request)(None, limits.max_rows.to_int64())
    .unwrap()
    .unwrap()
  assert_eq(initial.path, "/v1/entries?page_size=100")
  let rows = Array::makei(100, index => "{\"id\":\"\{index}\"}").join(",")
  let first = accepted_list_fixture(
    @utf8.encode(
      "{\"entries\":[" + rows + "],\"more\":true,\"cursor\":\"next\"}",
    ),
  )
  let quote = codec.response_capacity.unwrap()
  let first_capacity = quote(initial, first).unwrap()
  guard (codec.consume)(initial, first, limits.max_rows.to_int64()).unwrap().projection
    is TypedRows(first_page) &&
    first_page.position is Cursor(cursor) else {
    fail("Expected a full first page and its original cursor")
  }
  assert_eq(first_page.rows.length(), 100)
  let remaining = limits.max_rows.to_int64() -
    first_page.rows.length().to_int64()
  let next = (codec.request)(Some(cursor), remaining).unwrap().unwrap()
  assert_eq(next.path, "/v1/entries?page_size=100&start_cursor=next")
  let last = accepted_list_fixture(
    b"{\"entries\":[{\"id\":\"100\"}],\"more\":false,\"cursor\":null}",
  )
  let second_capacity = quote(next, {
    ..last,
    received_bytes: first.received_bytes + last.received_bytes,
    received_responses: 2,
    largest_received_body: first.largest_received_body,
  }).unwrap()
  guard (codec.consume)(next, last, remaining).unwrap().projection
    is TypedRows(second_page) &&
    second_page.position is Done else {
    fail("Expected the terminal page")
  }
  assert_eq(first_page.rows.length() + second_page.rows.length(), 101)
  assert_eq(second_page.row_keys, Some(["100"]))
  assert_true(second_capacity.retained_bytes > first_capacity.retained_bytes)
}

///|
test "omitted HTTP Source limits reserve one detail per admitted row" {
  let profile = installed_http_source_profile(http_source_site_fixture("1", ""))
  let size = profile.dimensions.unwrap()
  let list = installed_declared_http_list_limits(
    profile,
    size,
    None,
    false,
    false,
  ).unwrap()
  let details = installed_declared_http_list_limits(
    profile,
    size,
    None,
    false,
    true,
  ).unwrap()
  assert_eq(list.quoted_responses, size.pages)
  assert_eq(details.quoted_responses, size.requests)
  assert_eq(size.requests, size.pages + size.rows)
  assert_eq(list.max_rows, details.max_rows)
  assert_eq(list.page_size, details.page_size)
  assert_true(details.quoted_responses > 10000)
}

///|
test "an adopted HTTP Site binds only the selected resource classification to its declaration" {
  let profile_wire = @source.parse_json_bytes(
    b"{\"connectorId\":\"original-directory\"}",
    { max_input_bytes: 128, max_nodes: 16, max_depth: 4, },
  ).unwrap()
  let profile = installed_http_source_profile(
    @decode.admit(profile_wire, {
      max_nodes: 16,
      max_depth: 4,
      max_string_bytes: 128,
      max_total_string_bytes: 128,
    }).unwrap(),
  )
  let adoption : InstalledHttpSourceAdoption = {
    profile,
    origin: "https://service.example",
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => true,
  }
  let site = extra => {
    admit_installed_http_source_site(
      http_source_site_fixture("1", extra),
      "test-site/0.1",
    ).unwrap()
  }
  let admit = selected => {
    admit_installed_declared_http_list(
      selected,
      fixture_declared_http_list(),
      (),
    ).map(installed_http_source_admission)
  }
  let read = extra => {
    site(extra).admit_classified_source(adoption, admit).unwrap()
  }
  let related = ",\"resourceClassifications\":{\"entries\":\"internal\",\"other\":\"restricted\"}"
  let original = read(related)
  let independently_read = read(related)
  let view = original.definition.declaration.views[0]
  let same_view = independently_read.definition.declaration.views[0]
  assert_eq(view.classification, "internal")
  assert_eq(view.source_ref, same_view.source_ref)
  assert_eq(view.view_cid, same_view.view_cid)
  assert_eq(view.data_policy_cid, same_view.data_policy_cid)
  assert_eq(
    original.definition.declaration.catalog_cid,
    independently_read.definition.declaration.catalog_cid,
  )
  let missing = read("")
  let unrelated = read(
    ",\"resourceClassifications\":{\"other\":\"restricted\"}",
  )
  let unknown = missing.definition.declaration.views[0]
  assert_eq(unknown.classification, "unknown")
  assert_eq(
    unknown.view_cid,
    unrelated.definition.declaration.views[0].view_cid,
  )
  assert_true(unknown.data_policy_cid != view.data_policy_cid)
  assert_true(unknown.view_cid != view.view_cid)

  // Restored connector evidence remains authoritative. A Site cannot give an
  // existing View a weaker classification or silently replace its policy CID.
  let published = _ => Ok(original)
  assert_eq(
    site(",\"resourceClassifications\":{\"entries\":\"public\"}")
    .admit_classified_source(adoption, published)
    .unwrap().definition.declaration.views[0].data_policy_cid,
    view.data_policy_cid,
  )
  assert_true(
    site(",\"resourceClassifications\":{\"entries\":\"restricted\"}").admit_classified_source(
      adoption, published,
    )
    is Err(Profile),
  )
}
