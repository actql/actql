///|
fn limits() -> @list.DecodeLimits {
  {
    max_bytes: 8192,
    max_nodes: 512,
    max_depth: 16,
    max_rows: 10,
    max_cursor_bytes: 64,
    max_value_nodes: 100,
    max_value_text_bytes: 4096,
  }
}

///|
fn project(text : String) -> Result[SlackListPage, @list.ListIssue] {
  project_slack_list(users_definition(), @utf8.encode(text), limits())
}

///|
fn rejected(text : String) -> Unit raise {
  match project(text) {
    Err(_) => ()
    Ok(_) => fail("Expected whole Slack user page refusal")
  }
}

///|
fn issue(bytes : Bytes, bound : @list.DecodeLimits) -> @list.ListIssue raise {
  match project_slack_list(users_definition(), bytes, bound) {
    Err(value) => value
    Ok(_) => fail("Expected exact Slack refusal")
  }
}

///|
test "declared Slack lists keep original IDs and opaque cursors on empty pages" {
  for
    (resource, field) in [
      ("users", "members"),
      ("channels", "channels"),
      ("conversations", "channels"),
    ] {
    let spec = slack_http_list_definition(resource).unwrap().list
    assert_eq(spec.unique_key, Some("id"))
    let empty = @utf8.encode(
      "{\"ok\":true,\"" +
      field +
      "\":[],\"response_metadata\":{\"next_cursor\":\"opaque+/=\"}}",
    )
    let input = @list.admit_response(empty, 8192, 512, 16).unwrap()
    let page = @list.read_page(spec, (), input, limits()).unwrap()
    assert_eq(page.next_cursor, Some("opaque+/="))
    assert_true(@list.page_keys(page).is_empty())
    let body = @utf8.encode(
      "{\"ok\":false,\"error\":\"ratelimited\",\"" + field + "\":[]}",
    )
    let input = @list.admit_response(body, 8192, 512, 16).unwrap()
    assert_true(
      @list.read_page(spec, (), input, limits())
      is Err(ProviderError("ratelimited")),
    )
  }
  assert_true(slack_http_list_definition("messages") is Err(_))
}

///|
test "declared Slack lists retain the whole catalogue and provider-specific refusal" {
  for
    (resource, columns, types) in [
      ("users", 8, None),
      ("channels", 8, Some("public_channel,private_channel")),
      ("conversations", 10, Some("public_channel,private_channel,mpim,im")),
    ] {
    let list = slack_http_list_definition(resource).unwrap().list
    assert_eq(@list.column_names(list).length(), columns)
    let fixed = Map::from_array(list.request.fixed)
    assert_eq(fixed.get("types"), types)
    if types is Some(_) {
      let refused = b"{\"ok\":false,\"error\":\"missing_scope\"}"
      let input = @list.admit_response(refused, 8192, 512, 16).unwrap()
      assert_true(
        @list.read_page(list, (), input, limits())
        is Err(ProviderError("missing_scope")),
      )
    }
  }
  let conversations = slack_http_list_definition("conversations").unwrap().list
  let direct = b"{\"ok\":true,\"channels\":[{\"id\":\"D1\",\"is_im\":true,\"user\":\"U1\"}]}"
  let input = @list.admit_response(direct, 8192, 512, 16).unwrap()
  let exact = @list.read_page(conversations, (), input, {
    ..limits(),
    max_value_text_bytes: 4,
  }).unwrap()
  assert_eq(
    @list.rows_wire(exact, ["id", "kind", "user"][:], 8192, 512, 16).unwrap(),
    "[{\"id\":\"D1\",\"kind\":\"im\",\"user\":\"U1\"}]",
  )
  assert_true(
    @list.read_page(conversations, (), input, {
      ..limits(),
      max_value_text_bytes: 3,
    })
    is Err(BudgetExceeded),
  )
}

///|
test "Slack user page retains exact identity profile values nullable absence and opaque continuation" {
  let body =
    #|{"ok":true,"members":[{"id":"U1","name":"original","real_name":"legacy copy","profile":{"real_name":"観測 é","display_name":"","email":null,"title":"bounded vendor extra"},"tz":"Asia/Tokyo","is_bot":false,"deleted":true},{"id":"U2","profile":null}],"response_metadata":{"next_cursor":"a+/= é"},"cache_ts":123}
  let page = project(body).unwrap()
  assert_eq(page.data.response_sha256, @sha.hex(@utf8.encode(body)))
  assert_eq(page.data.next_cursor, Some("a+/= é"))
  assert_eq(@list.page_keys(page.data).to_owned(), ["U1", "U2"])
  assert_eq(
    @list.rows_wire(
      page.data,
      @list.column_names(users_definition().spec)[:],
      8192,
      100,
      8,
    ).unwrap(),
    (
      #|[{"id":"U1","name":"original","real_name":"観測 é","display_name":"","email":null,"tz":"Asia/Tokyo","is_bot":false,"deleted":true},{"id":"U2","name":null,"real_name":null,"display_name":null,"email":null,"tz":null,"is_bot":null,"deleted":null}]
    ),
  )
}

///|
test "Slack user terminal empty page is distinct from a page with an opaque next cursor" {
  for
    body in [
      "{\"ok\":true,\"members\":[]}", "{\"ok\":true,\"members\":[],\"response_metadata\":{}}",
      "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":\"\"}}",
      "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":null}}",
    ] {
    let page = project(body).unwrap()
    assert_eq(page.data.next_cursor, None)
    assert_eq(@list.page_keys(page.data).to_owned(), [])
  }
  let page = project(
    "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":\"original\"}}",
  ).unwrap()
  assert_eq(page.data.next_cursor, Some("original"))
  let terminal = project(
    "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"name\":\"original\"}],\"response_metadata\":{\"next_cursor\":null}}",
  ).unwrap()
  assert_eq(terminal.data.next_cursor, None)
  assert_eq(@list.page_keys(terminal.data).to_owned(), ["U1"])
}

///|
test "Slack API errors malformed members and ambiguous continuation do not become empty success" {
  for
    body in [
      "{}", "null", "{\"ok\":false,\"members\":[]}", "{\"ok\":true}", "{\"ok\":true,\"members\":null}",
      "{\"ok\":true,\"members\":{}}", "{\"ok\":true,\"members\":[],\"error\":\"ratelimited\"}",
      "{\"ok\":true,\"members\":[],\"response_metadata\":null}", "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":false}}",
      "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":[]}}",
      "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":3}}", "{\"ok\":true,\"members\":[],\"ok\":false}",
      "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"name\":\"one\",\"name\":\"two\"}]}",
      "{\"ok\":true,\"members\":[]}{}",
    ] {
    rejected(body)
  }
}

///|
test "Slack user every declared cell and same page key is checked before projection" {
  for
    body in [
      "{\"ok\":true,\"members\":[{}]}", "{\"ok\":true,\"members\":[{\"id\":null}]}",
      "{\"ok\":true,\"members\":[{\"id\":\"\"}]}", "{\"ok\":true,\"members\":[{\"id\":\"U1\"},{\"id\":\"U1\"}]}",
      "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"profile\":[]}]}", "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"profile\":{\"email\":false}}]}",
      "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"name\":8}]}", "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"is_bot\":\"false\"}]}",
      "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"deleted\":0}]}",
    ] {
    rejected(body)
  }
  let page = project("{\"ok\":true,\"members\":[{\"id\":\"U1\"}]}").unwrap()
  assert_eq(
    @list.rows_wire(page.data, ["id"][:], 100, 20, 8).unwrap(),
    "[{\"id\":\"U1\"}]",
  )
  assert_eq(
    @list.rows_wire(page.data, ["email", "email"][:], 100, 20, 8),
    Err(InvalidSelection("email")),
  )
  assert_eq(
    @list.rows_wire(page.data, ["unknown"][:], 100, 20, 8),
    Err(InvalidSelection("unknown")),
  )
}

///|
test "Slack nullable fields never infer scope permission or fabricate booleans and names" {
  let page = project(
    "{\"ok\":true,\"members\":[{\"id\":\"U1\",\"real_name\":\"not profile\",\"deleted\":null}]}",
  ).unwrap()
  assert_eq(
    @list.rows_wire(
      page.data,
      ["real_name", "email", "is_bot", "deleted"][:],
      200,
      20,
      8,
    ).unwrap(),
    "[{\"real_name\":null,\"email\":null,\"is_bot\":null,\"deleted\":null}]",
  )
  assert_eq(
    @list.schema_wire(users_definition().spec, 2048, 100, 8).unwrap(),
    (
      #|{"deleted":{"nullable":true,"type":"boolean"},"display_name":{"nullable":true,"type":"string"},"email":{"nullable":true,"type":"string"},"id":{"nullable":false,"type":"string"},"is_bot":{"nullable":true,"type":"boolean"},"name":{"nullable":true,"type":"string"},"real_name":{"nullable":true,"type":"string"},"tz":{"nullable":true,"type":"string"}}
    ),
  )
  assert_eq(
    @list.facts_wire(users_definition().spec),
    "{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}",
  )
}

///|
test "Slack user original raw cursor value and output budgets fail before partial rows" {
  let body = @utf8.encode("{\"ok\":true,\"members\":[{\"id\":\"U1\"}]}")
  assert_eq(issue(body, { ..limits(), max_bytes: 1, }), BudgetExceeded)
  assert_eq(issue(body, { ..limits(), max_nodes: 1, }), BudgetExceeded)
  assert_eq(issue(body, { ..limits(), max_value_nodes: 7, }), BudgetExceeded)
  assert_eq(
    issue(body, { ..limits(), max_value_text_bytes: 1, }),
    BudgetExceeded,
  )
  assert_eq(issue(body, { ..limits(), max_rows: 0, }), InvalidLimits)
  let cursor = @utf8.encode(
    "{\"ok\":true,\"members\":[],\"response_metadata\":{\"next_cursor\":\"é\"}}",
  )
  assert_eq(issue(cursor, { ..limits(), max_cursor_bytes: 1, }), BudgetExceeded)
  let page = project_slack_list(users_definition(), body, limits()).unwrap()
  assert_eq(
    @list.rows_wire(page.data, ["id"][:], 1, 100, 8),
    Err(BudgetExceeded),
  )
}
