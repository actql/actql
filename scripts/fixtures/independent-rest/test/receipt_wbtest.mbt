///|
async test "a definition-only REST Source publishes two ordered pages" {
  let registration = @registered.installed_http_source_registration(
    @registered.installed_http_source_profile_version("sample_http"),
  ).unwrap()
  guard registration.reader is Rest(read) else {
    fail("expected a declaration-only reader")
  }
  let definition = read().unwrap()
  let prepared = registration.reader.prepare().unwrap()
  assert_eq(prepared.origin.select(None), Some(definition.origin))
  assert_eq(
    prepared.origin.select(Some("https://mock.example")),
    Some("https://mock.example"),
  )
  assert_eq(registration.site_version, "actql-installed-sample-http-site/0.1")
  assert_eq(definition.origin, "https://source.example")
  assert_eq(definition.resource_kind, "entries")
  assert_eq(definition.page_limit, Some(1))
  let spec = definition.list
  let profile = @source.parse_json_bytes_preserving(
    b"{\"connectorId\":\"sample_http\"}",
    { max_input_bytes: 128, max_depth: 4, max_nodes: 8, },
  ).unwrap()
  let profile = @decode.admit(profile, {
    max_depth: 4, max_nodes: 8, max_string_bytes: 64, max_total_string_bytes: 128,
  }).unwrap()
  let admitted = @local.admit_installed_rest_list({
    profile: @local.installed_http_source_profile(profile),
    origin: definition.origin,
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => true,
  }, definition).unwrap()
  assert_eq(admitted.operations.length(), 1)
  assert_true(admitted.operations[0].route is FixedPath("/v1/entries", ExactPath))
  let limits : @list.DecodeLimits = {
    max_bytes: 256,
    max_nodes: 32,
    max_depth: 8,
    max_rows: 1,
    max_cursor_bytes: 64,
    max_value_nodes: 8,
    max_value_text_bytes: 128,
  }
  let paths = []
  let rows = []
  let declared : @read.ReadDeclaration[@list.Page, String, @list.ListIssue, Unit] = {
    next: position => {
      let args = @list.request_query(
        spec.request,
        definition.page_limit.unwrap(),
        position.cursor,
      )
      guard @http.credential_query_target(spec.request.path, args[:], 128)
        is Some(target) else { return Err(InvalidResponse) }
      Ok(Some({
        operation: spec.request.operation,
        verb: Get,
        path: target.text(),
        headers: [],
        response_headers: [],
        body: b"",
        max_request_bytes: 0,
        max_response_bytes: limits.max_bytes,
      }))
    },
    accept: (receipt, _, _, _) => {
      @list.read_response(spec, (), receipt.response.body, limits).map(page => {
        let next : @read.Position = match page.next_cursor {
          Some(cursor) => Cursor(cursor)
          None => Done
        }
        Rows(page, @list.row_count(page), next, receipt.use_cid)
      })
    },
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: page => Some(@list.page_keys(page).to_owned()),
  }
  let custody : @read.ReadCustody[@list.Page, String, String] = {
    current: () => Ok(()),
    observe: (_, _) => Ok(()),
    consume: (page, evidence, _) => {
      guard @list.rows_wire(page, ["id", "label"][:], 256, 32, 8)
        is Ok(wire) else { return Err("row publication refused") }
      rows.push((evidence, wire))
      Ok(())
    },
  }
  let accepted = @read.read_with_evidence(
    declared,
    { max_requests: 2, max_rows: 2L, },
    (request, _, _) => {
      paths.push(request.path)
      guard request.operation == "sample_http:entries:list" && request.verb is Get else {
        return Err("unexpected request")
      }
      let body = match request.path {
        "/v1/entries?limit=1" => b"{\"entries\":[{\"id\":\"one\",\"label\":\"first\"}],\"cursor\":\"opaque/+\"}"
        "/v1/entries?limit=1&after=opaque%2F%2B" => b"{\"entries\":[{\"id\":\"two\",\"label\":\"second\"}]}"
        _ => return Err("unexpected cursor target")
      }
      Ok(({
        response: { accepted: true, status: 200, headers: [], body, },
        use_cid: request.path,
      }, request.path))
    },
    custody,
    max_pages=Some(2),
  ).unwrap()
  assert_eq(paths, ["/v1/entries?limit=1", "/v1/entries?limit=1&after=opaque%2F%2B"])
  assert_eq(accepted.map(page => (page.use_cid, page.rows)), [(paths[0], 1), (paths[1], 1)])
  assert_eq(rows, [
    (paths[0], "[{\"id\":\"one\",\"label\":\"first\"}]"),
    (paths[1], "[{\"id\":\"two\",\"label\":\"second\"}]"),
  ])
}
