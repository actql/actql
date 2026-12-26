///|
test "projected HTTP rows retain the original key with a bounded selected wire" {
  let base = installed_json_source_reader_policy(0, 0).unwrap().limits
  let limits = {
    ..base,
    page_rows: 2,
    max_rows: 3,
    quoted_responses: 4,
    identity_bytes: 16,
    wire_bytes: 64,
    wire_nodes: 16,
    wire_depth: 8,
  }
  let bounds = installed_projected_read_bounds(limits, 1024)
  assert_eq(bounds.page_size, 2)
  assert_eq(bounds.max_rows, 3)
  assert_eq(bounds.max_requests, 4)
  assert_eq(bounds.max_request_bytes, 1024)
  let projection : InstalledProjectedHttpRead = {
    columns: ["title", "labels"],
    column_contract: index => {
      let text = @contract.primitive(StringType, nullable=false)
      if index == 0 {
        Some(text)
      } else {
        @contract.array_contract(text, nullable=false)
      }
    },
    limits,
    bounds,
  }
  let rows : Array[Json] = [
    {
      "title": "first",
      "number": "9007199254740993",
      "labels": ["first", "second"],
    },
  ]
  let original : @reader.Page[Array[Json]] = Rows(rows, 1, Done, "original-use")
  let reply = accepted_list_fixture(b"[]")
  let mut funds = 0
  let receiving = {
    ..reply,
    fund_workspace: _ => {
      funds += 1
      true
    },
  }
  guard projection.project_page(receiving, original, "number", 1L).unwrap()
    is Rows(page) else {
    abort("expected the selected row page")
  }
  assert_eq(funds, 1)
  assert_eq(page.row_keys, Some(["9007199254740993"]))
  assert_eq(
    page.rows_wire,
    "[{\"title\":\"first\",\"labels\":[\"first\",\"second\"]}]",
  )
  let wire_bound = projection.projected_wire_node_bound(rows)
  assert_true(wire_bound < limits.wire_nodes)
  let bounded = {
    ..projection,
    limits: { ..projection.limits, wire_nodes: wire_bound, },
  }
  guard bounded.project_page(reply, original, "number", 1L).unwrap()
    is Rows(bounded_page) else {
    abort("expected the selected row page at the quoted bound")
  }
  assert_eq(bounded_page.rows_wire, page.rows_wire)
  let unfunded = { ..reply, fund_workspace: _ => false, }
  assert_true(
    projection.project_page(unfunded, original, "number", 1L)
    is Err(ResponseCapacity),
  )
  let visible_number = {
    ..projection,
    columns: ["number"],
    column_contract: _ => {
      Some(@contract.primitive(Signed64Type, nullable=false))
    },
  }
  guard visible_number.rows(reply, rows, Some("number"), Done, 1L).unwrap()
    is Rows(number) else {
    abort("expected the signed integer in the selected row")
  }
  assert_eq(number.rows_wire, "[{\"number\":\"9007199254740993\"}]")
  let equal_rows : Array[Json] = [{ "number": "7" }, { "number": "7" }]
  guard visible_number.project_keyless_rows(reply, equal_rows, 2L).unwrap()
    is Rows(keyless) else {
    abort("expected an ordered keyless page")
  }
  assert_eq(keyless.row_keys, None)
  assert_eq(keyless.row_count, 2)
  assert_eq(keyless.rows_wire, "[{\"number\":\"7\"},{\"number\":\"7\"}]")
  assert_true(
    visible_number.project_keyless_rows(reply, equal_rows, 1L) is Err(RowBound),
  )
  assert_true(
    projection.rows(reply, rows, Some("number"), Done, 0L) is Err(RowBound),
  )
  let short = {
    ..projection,
    limits: { ..projection.limits, wire_bytes: page.rows_wire.length() - 1, },
  }
  assert_true(
    short.rows(reply, rows, Some("number"), Done, 1L) is Err(ResponseCapacity),
  )
}

///|
test "projected HTTP capacity counts prior received bodies and rejects a prefix above its bound" {
  let limits : InstalledJsonSourceReaderLimits = {
    response_bytes: 1024,
    total_response_bytes: 2048L,
    response_nodes: 32,
    response_depth: 12,
    page_rows: 2,
    max_rows: 2,
    quoted_responses: 3,
    page_size: 2,
    cursor_bytes: 32L,
    identity_bytes: 32,
    target_bytes: 256,
    value_nodes: 64,
    value_text_bytes: 1024,
    wire_nodes: 64,
    wire_bytes: 1024,
    wire_depth: 12,
  }
  let first = accepted_list_fixture(b"{\"data\":[]}")
  let two = {
    ..first,
    received_bytes: first.received_bytes * 2L,
    received_responses: 2,
  }
  let single_structure = empty_projected_response_structure.observe(
    first.body(),
    limits.response_nodes,
    limits.response_depth,
  )
  let prefix_structure = single_structure.observe(
    first.body(),
    limits.response_nodes,
    limits.response_depth,
  )
  let single = installed_projected_http_response_capacity(
    limits, 2, 256, first, single_structure,
  ).unwrap()
  let prefix = installed_projected_http_response_capacity(
    limits, 2, 256, two, prefix_structure,
  ).unwrap()
  let output_only = installed_projected_http_response_capacity(
    limits, 1, 256, two, prefix_structure,
  ).unwrap()
  let layout = installed_projected_list_column_capacity([
    @list.column("id", StringType, ["id"], nullable=false),
    @list.column("title", StringType, ["fields", "title"]),
    @list.derived_column("kind", StringType, (_, _) => Err(InvalidCell("kind"))),
  ]).unwrap()
  let text = @contract.primitive(StringType, nullable=false)
  let nested : @list.Column = {
    name: "nested",
    contract: @contract.array_contract(text, nullable=false).unwrap(),
    source: ArrayElements(["items"], At([])),
  }
  let nested_layout = installed_projected_list_column_capacity([nested]).unwrap()
  let raw_array_layout = installed_projected_list_column_capacity([
    { ..nested, source: At(["items"]), },
  ]).unwrap()
  assert_true(nested_layout.retained_bytes > raw_array_layout.retained_bytes)
  let nested_prefix = installed_projected_http_response_capacity(
    limits,
    2,
    256,
    two,
    prefix_structure,
    layout=Some(nested_layout),
  ).unwrap()
  assert_eq(
    nested_prefix.retained_bytes,
    prefix.retained_bytes + nested_layout.retained_bytes,
  )
  assert_eq(
    nested_prefix.execution_bytes,
    prefix.execution_bytes + nested_layout.execution_bytes,
  )
  assert_true(layout.retained_bytes > 0L)
  let with_layout = installed_projected_http_response_capacity(
    limits,
    2,
    256,
    two,
    prefix_structure,
    layout=Some(layout),
  ).unwrap()
  assert_eq(
    with_layout.retained_bytes,
    prefix.retained_bytes + layout.retained_bytes,
  )
  assert_eq(
    with_layout.execution_bytes,
    prefix.execution_bytes + layout.execution_bytes,
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(prefix) >
    @execution.execution_capacity_retained_bytes(single),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(prefix) >
    @execution.execution_capacity_execution_bytes(output_only),
  )
  assert_true(
    installed_projected_http_response_capacity(
      limits,
      2,
      256,
      { ..two, received_bytes: limits.total_response_bytes + 1L, },
      prefix_structure,
      layout=Some(layout),
    )
    is Err(ResponseCapacity),
  )
}

///|
test "an adopted projected reader funds received data without prepaying its key limits" {
  let limits : InstalledJsonSourceReaderLimits = {
    response_bytes: 4000000,
    response_nodes: 400000,
    response_depth: 32,
    total_response_bytes: 48000000L,
    page_rows: 100,
    max_rows: 100,
    quoted_responses: 11,
    page_size: 2000,
    cursor_bytes: 2048L,
    identity_bytes: 4000000,
    target_bytes: 24000000,
    value_nodes: 400000,
    value_text_bytes: 4000000,
    wire_bytes: 4000000,
    wire_nodes: 400000,
    wire_depth: 32,
  }
  let first = installed_projected_http_capacity(
    limits, 3, 0, 0L, 0, 0, empty_projected_response_structure,
  ).unwrap()
  let reply = accepted_list_fixture(b"{\"records\":[{\"Id\":\"001A\"}]}")
  let short_structure = empty_projected_response_structure.observe(
    reply.body(),
    limits.response_nodes,
    limits.response_depth,
  )
  let received = installed_projected_http_response_capacity(
    limits, 3, 0, reply, short_structure,
  ).unwrap()
  let before_projected_rows = installed_projected_http_response_capacity(
    { ..limits, wire_nodes: projected_wire_node_floor, },
    3,
    0,
    reply,
    short_structure,
  ).unwrap()
  assert_eq(before_projected_rows.retained_bytes, received.retained_bytes)
  assert_true(before_projected_rows.execution_bytes < received.execution_bytes)
  // The adopted ID limit is unchanged. Key storage uses the actual key on
  // the same RowRun, so its multi-megabyte ceiling is not multiplied by rows.
  assert_eq(limits.identity_bytes, 4000000)
  assert_eq(
    installed_projected_http_capacity(
      { ..limits, identity_bytes: 4, },
      3,
      0,
      0L,
      0,
      0,
      empty_projected_response_structure,
    ).unwrap().execution_bytes,
    first.execution_bytes,
  )
  // Cursor capacity follows admitted progress, so a large page count and
  // cursor ceiling do not multiply into a reservation before the first GET.
  let many_pages = {
    ..limits,
    quoted_responses: 100000,
    cursor_bytes: 4000000L,
  }
  let unopened = installed_projected_http_capacity(
    many_pages, 3, 0, 0L, 0, 0, empty_projected_response_structure,
  ).unwrap()
  assert_eq(unopened.retained_bytes, first.retained_bytes)
  assert_eq(unopened.execution_bytes, first.execution_bytes)
  let cursors = empty_http_source_text_inventory.append("opaque/+ =")
  let next_page = cursors.add_capacity(received).unwrap()
  assert_true(next_page.retained_bytes > received.retained_bytes)
  assert_true(next_page.execution_bytes > received.execution_bytes)
  assert_true(first.execution_bytes < received.execution_bytes)
  assert_true(received.execution_bytes < client_local_execution_byte_ceiling())
  let text = "long text 「\u{1F4C5}」 [,:] ".repeat(10000)
  let body = @utf8.encode(
    "{\"records\":[{\"Id\":\"001A\",\"Note\":\"" + text + "\"}]}",
  )
  let reply_with_text = accepted_list_fixture(body)
  let text_structure = empty_projected_response_structure.observe(
    body,
    limits.response_nodes,
    limits.response_depth,
  )
  assert_eq(text_structure.largest_nodes, 5)
  assert_eq(text_structure.key_bytes, 13L)
  assert_eq(text_structure.largest_key_bytes, 7)
  let incomplete = @source.observe_json_wire_structure(
    b"{\"a\":[\"not a key\",\"nor this\"],\"unterminated member\"", 3,
  )
  assert_eq(incomplete.key_bytes, 20)
  assert_eq(incomplete.largest_key_bytes, 19)
  let text_capacity = installed_projected_http_response_capacity(
    limits, 3, 0, reply_with_text, text_structure,
  ).unwrap()
  assert_true(text_capacity.retained_bytes > received.retained_bytes)
  assert_true(text_capacity.retained_bytes < 512L * 1024L * 1024L)
  assert_true(text_capacity.execution_bytes < 512L * 1024L * 1024L)
  assert_true(
    installed_projected_http_response_capacity(
      limits,
      3,
      0,
      { ..reply, largest_received_body: limits.response_bytes + 1, },
      short_structure,
    )
    is Err(ResponseCapacity),
  )
}

///|
test "an adopted HTTP publication keeps its classified View and rejects a changed policy" {
  let site_cursor = http_source_site_fixture("1", "")
  let site = admit_installed_http_source_site(site_cursor, "test-site/0.1").unwrap()
  let adoption : InstalledHttpSourceAdoption = {
    profile: installed_http_source_profile(site_cursor),
    origin: site.origin,
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => true,
  }
  let publication = (classification : String) => {
    let document : Json = {
      "views": [
        {
          "resource": "entries",
          "resource_kind": "directory_entries",
          "schema": { "id": { "nullable": false, "type": "string" } },
          "data_classification": classification,
        },
      ],
    }
    document
  }
  guard restore_installed_http_relation_views(
      adoption,
      "directory",
      "directory",
      "directory/0.1",
      publication("internal"),
    )
    is Ok(AdoptedDeclaration(original)) else {
    fail("The selected publication declaration must be restored")
  }
  let admit = (selected : InstalledHttpSourceAdoption, classification : String) => {
    let wire = @row_source_host.project_relation_declaration_input(
      publication(classification),
      65536,
      1024,
      16,
    ).unwrap()
    admit_installed_projected_http_source(
      selected,
      {
        catalog: RestoredRelation(
          connector_id="directory",
          registration="directory",
          revision="directory/0.1",
          wire~,
          original_catalog_cid=original.catalog_cid,
        ),
        authentication: @http.rest_bearer_auth(),
        operations: [],
        quota_refusal: None,
        max_page_size: None,
      },
      (_, _) => Err(InvalidResponse),
    )
  }
  let adopted = admit(adoption, "internal").unwrap().declaration
  assert_eq(adopted.views[0].classification, "internal")
  assert_eq(adopted.views[0].data_policy_cid, original.views[0].data_policy_cid)
  assert_eq(adopted.views[0].view_cid, original.views[0].view_cid)
  assert_true(admit(adoption, "restricted") is Err(Profile))
  assert_true(admit(adoption, "unknown") is Err(Profile))
  let with_site = classification => {
    let fields = ",\"resourceClassifications\":{\"entries\":\"" +
      classification +
      "\"}"
    let site = admit_installed_http_source_site(
      http_source_site_fixture("1", fields),
      "test-site/0.1",
    ).unwrap()
    site.admit_classified_source(adoption, selected => {
      admit(selected, "internal").map(installed_http_source_admission)
    })
  }
  assert_eq(
    with_site("public").unwrap().definition.declaration.catalog_cid,
    original.catalog_cid,
  )
  assert_true(with_site("restricted") is Err(Profile))
  assert_true(with_site("unknown") is Err(Profile))
}
