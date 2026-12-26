///|
#cfg(target="native")
test "Native transport quote rejects each invalid layout fact and overflow" {
  let selected : NativeRelationFileSelection = {
    directory: "/tmp",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let limits : NativeRelationFileLimits = {
    page: { max_bytes: 8192, max_nodes: 512, max_depth: 8, max_rows: 2, },
    max_work: 1000000,
    chunk_bytes: 7,
    diagnostic_ceiling: 128,
  }
  let layout = @files.native_filesystem_read_layout().unwrap()
  assert_true(
    file_capture_transport_capacity(selected, limits, layout) is Some(_),
  )
  assert_true(file_capture_metadata_capacity(selected, limits) is Some(_))
  // Independently counted listing-only issuer/callback/error/elapsed frontier:
  // H5/R8/W4 at the existing central 16/8/8 representation tariff.
  assert_eq(
    file_capture_metadata_capacity(selected, limits, listing=true).unwrap() -
    file_capture_metadata_capacity(selected, limits).unwrap(),
    176L,
  )
  // These are negative quote DATA, never synthetic physical originals.
  for
    invalid in [
      { ..layout, root_payload_bytes: -1L, },
      { ..layout, reader_payload_bytes: -1L, },
      { ..layout, observation_payload_bytes: -1L, },
      { ..layout, acquisition_payload_bytes: -1L, },
      { ..layout, external_object_overhead_bytes: -1L, },
      { ..layout, root_payload_bytes: 0L, },
      { ..layout, root_payload_bytes: 9223372036854775807L, },
      { ..layout, acquisition_payload_bytes: 9223372036854775807L, },
      { ..layout, external_object_overhead_bytes: 9223372036854775807L, },
    ] {
    assert_eq(file_capture_transport_capacity(selected, limits, invalid), None)
  }
  let two_buffers = { ..limits, page: { ..limits.page, max_bytes: 8193, }, }
  assert_eq(
    file_capture_transport_capacity(selected, two_buffers, layout).unwrap() -
    file_capture_transport_capacity(selected, limits, layout).unwrap(),
    2L,
  )
  let two_chunks = { ..limits, chunk_bytes: 8, }
  assert_eq(
    file_capture_transport_capacity(selected, two_chunks, layout).unwrap() -
    file_capture_transport_capacity(selected, limits, layout).unwrap(),
    2L,
  )
  let before_receive = file_capture_transport_capacity(
    selected,
    limits,
    layout,
    measured_transport_bytes=Some(0),
  ).unwrap()
  let observed_receive = file_capture_transport_capacity(
    selected,
    limits,
    layout,
    measured_transport_bytes=Some(421),
  ).unwrap()
  assert_eq(observed_receive - before_receive, 842L)
  assert_eq(
    file_capture_transport_capacity(selected, limits, layout).unwrap() -
    observed_receive,
    2L * (8192L - 421L),
  )
  assert_eq(
    file_capture_transport_capacity(
      selected,
      limits,
      layout,
      measured_transport_bytes=Some(8193),
    ),
    None,
  )
  // Same independently declared logical fixture, with no physical owner or
  // source read. Use the selected diagnostic directory when one was provided;
  // /tmp is otherwise only finite quote DATA, never a fallback read authority.
  let (declaration, _, acquisition) = capture_fixture_logical()
  let fixture_selection = {
    ..selected,
    directory: @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap_or(
      "/tmp",
    ),
    name: "row-source-input",
  }
  let quote = capture_fixture_quote(
    declaration, acquisition, fixture_selection, limits,
  )
  capture_fixture_report_quote("quote-only", quote)
  assert_true(quote.total_retained >= quote.metadata)
  assert_true(quote.total_execution >= quote.total_retained)
}

///|
#cfg(target="native")
test "relation file preflight quotes the same complete constructor overlap without acquisition" {
  let (declaration, requirement, acquisition) = capture_fixture_logical()
  let limits = capture_fixture_limits()
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let expected = capture_fixture_quote(
    declaration, acquisition, selection, limits,
  )
  let actual = native_relation_file_capture_limits(
    declaration, requirement, acquisition, selection, limits,
  ).unwrap()
  assert_eq(actual.planning_work, 0)
  assert_eq(actual.attempts, 1)
  assert_eq(actual.holdings, 1)
  assert_eq(actual.transfer_bytes, limits.page.max_bytes.to_int64())
  assert_eq(actual.retained_bytes, expected.total_retained)
  assert_eq(actual.execution_bytes, expected.total_execution)
}

///|
#cfg(target="native")
test "Native prepared File provider quotes its exact ordered projection" {
  let declaration = @rows.restore_relation_row_declaration(
    "ordered",
    "fixture",
    "fixture/0.1",
    @rows.project_relation_declaration_input(
      {
        "views": [
          {
            "resource": "records",
            "resource_kind": "record",
            "schema": {
              "site": { "type": "string", "nullable": false },
              "serial": { "type": "int64", "nullable": false },
            },
            "facts": {
              "relation_keys": { "candidate_keys": [["site", "serial"]] },
            },
          },
        ],
      },
      65536,
      8192,
      32,
    ).unwrap(),
    None,
  ).unwrap()
  let limits = capture_fixture_limits()
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: Some(["keys"]),
    primary_identity: "site",
  }
  let selected = prepare_native_relation_file_provider(
    declaration,
    selection,
    limits,
    response_measured=true,
    ordered_fields=Some(["site", "serial"]),
  ).unwrap()
  assert_true(selected.ordered_key is Some(_))
  let ordinary_geometry = file_capture_provider_capacity(
    selection,
    limits,
    @rows.relation_document_prepared_contract(selected.prepared_contract),
    prepared_contract=Some(selected.prepared_contract),
    response_bytes=Some(1),
  ).unwrap()
  let wrapper = @execution.preparation_representation_cost({
    record_headers: 1L,
    reference_slots: 2L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let capacity = selected.capacity()
  assert_eq(
    @execution.execution_capacity_execution_bytes(capacity),
    @execution.execution_capacity_execution_bytes(ordinary_geometry) + wrapper,
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_retained_bytes(ordinary_geometry) + wrapper,
  )
  let key = "[\"west\",\"-9223372036854775808\"]"
  let initial = native_ordered_target_capture_initial_capacity(selected, 0).unwrap()
  let legacy = native_relation_file_delete_target_read_io_capacity(
    selected,
    response_bytes=Some(0),
  ).unwrap()
  let observed_empty = native_relation_file_delete_target_read_io_capacity(
    selected,
    response_bytes=Some(0),
    ordered_wire_utf16=Some(key.length()),
  ).unwrap()
  let measured = native_relation_file_delete_target_read_io_capacity(
    selected,
    response_bytes=Some(96),
    ordered_wire_utf16=Some(key.length()),
  ).unwrap()
  let maximum = native_relation_file_delete_target_read_io_capacity(selected).unwrap()
  let execution = @execution.execution_capacity_execution_bytes
  assert_true(execution(initial) < execution(legacy))
  assert_true(execution(initial) < execution(maximum))
  assert_true(execution(observed_empty) < execution(measured))
  assert_true(execution(measured) < execution(maximum))
  assert_true(native_ordered_target_capture_selector_valid(selected, key))
  assert_false(
    native_ordered_target_capture_selector_valid(selected, "\"west\""),
  )
  assert_false(native_ordered_target_capture_selector_valid(selected, "[[[]]]"))
  assert_true(
    !file_listing_fields_valid(selected, {
      name: "site",
      version: "site",
      media_type: "site",
      path: None,
    }),
  )
  assert_true(
    prepare_native_relation_file_provider(
      declaration,
      { ..selection, primary_identity: "serial", },
      limits,
      ordered_fields=Some(["serial", "site"]),
    )
    is Err(Mapping(_)),
  )
}

///|
#cfg(target="native")
test "completed Native Query keeps its full original typed projection and initial peak" {
  let declaration = capture_fixture_declaration()
  let limits = capture_fixture_limits()
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let provider = prepare_native_relation_file_provider(
    declaration,
    selection,
    limits,
    response_measured=true,
  ).unwrap()
  let contract = @rows.relation_document_prepared_contract(
    provider.prepared_contract,
  )
  // The numeric field is not the closed Text-only narrowing profile. Keep
  // the original whole Value geometry for either response length. Borrowed
  // input String backing has its own actual-byte bound; output/Decimal
  // geometry is never inferred from that physical count.
  let projection = @rows.relation_document_projection_construction_inventory(
    {
      original: contract,
      items_path_depth: 1,
      key_path_depth: None,
      writable_fields: 0,
    },
    limits.page,
  ).unwrap()
  let projected = @execution.preparation_representation_cost(projection).unwrap()
  let initial = provider.capacity()
  for bytes in [62, limits.page.max_bytes] {
    let retained = @rows.relation_document_projection_retained_inventory(
      {
        original: contract,
        items_path_depth: 1,
        key_path_depth: None,
        writable_fields: 0,
      },
      limits.page,
      bytes.to_int64(),
    ).unwrap()
    let retained_bytes = @execution.preparation_representation_cost(retained).unwrap()
    let remaining = file_provider_completed_query_capacity(provider, bytes).unwrap()
    assert_eq(
      @execution.execution_capacity_retained_bytes(remaining),
      retained_bytes,
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(remaining),
      retained_bytes,
    )
    let full = file_capture_provider_capacity(
      selection,
      limits,
      contract,
      prepared_contract=Some(provider.prepared_contract),
      response_bytes=Some(bytes),
    ).unwrap()
    let raw = @rows.relation_document_raw_construction_inventory(
      file_capture_response_backing_page(limits.page, Some(bytes)).unwrap(),
    ).unwrap()
    let transport = file_capture_transport_capacity(
      selection,
      limits,
      @files.native_filesystem_read_layout().unwrap(),
    ).unwrap()
    let full_bytes = @execution.execution_capacity_execution_bytes(full)
    assert_eq(@execution.execution_capacity_retained_bytes(full), full_bytes)
    assert_eq(
      full_bytes,
      projected +
      @execution.preparation_representation_cost(raw).unwrap() +
      transport,
    )
    assert_true(full_bytes > retained_bytes)
  }
  assert_true(file_provider_completed_query_capacity(provider, -1) is None)
  assert_true(
    file_provider_completed_query_capacity(provider, limits.page.max_bytes + 1)
    is None,
  )
  assert_true(physical_equal(provider.capacity(), initial))
}

///|
#cfg(target="native")
test "declared flat File read quotes received backing with original admission limits" {
  let declaration = capture_fixture_declaration()
  let limits = capture_fixture_limits()
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let provider = prepare_native_relation_file_provider(
    declaration,
    selection,
    limits,
    response_measured=true,
    measure_flat_read=true,
  ).unwrap()
  let full = prepare_native_relation_file_provider(
    declaration,
    selection,
    limits,
    response_measured=true,
  ).unwrap()
  let measured = provider.read_projection_backing_page(Some(62)).unwrap()
  let expected_nodes = Int32::min(limits.page.max_nodes, 62)
  assert_eq(measured.max_nodes, expected_nodes)
  assert_true(measured.max_bytes >= 62)
  assert_true(measured.max_bytes < limits.page.max_bytes)
  assert_eq(provider.limits.page.max_bytes, limits.page.max_bytes)
  assert_eq(measured.max_rows, limits.page.max_rows)
  assert_eq(measured.max_depth, limits.page.max_depth)
  assert_true(
    @execution.execution_capacity_retained_bytes(provider.capacity()) <
    @execution.execution_capacity_retained_bytes(full.capacity()),
  )
  assert_true(provider.read_projection_backing_page(Some(-1)) is None)
  assert_true(
    provider.read_projection_backing_page(Some(limits.page.max_bytes + 1))
    is None,
  )
  let retained = file_provider_completed_query_capacity(provider, 62).unwrap()
  let full_retained = file_provider_completed_query_capacity(full, 62).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(retained) <
    @execution.execution_capacity_retained_bytes(full_retained),
  )
}

///|
test "relation file preflight rejects equivalent declaration foreign requirement and wrong resource" {
  let (declaration, requirement, acquisition) = capture_fixture_logical()
  let (other, other_requirement, _) = capture_fixture_logical()
  let limits = capture_fixture_limits()
  let selection : NativeRelationFileSelection = {
    directory: "/not-opened",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  assert_true(
    native_relation_file_capture_limits(
      other, requirement, acquisition, selection, limits,
    )
    is Err(Row(@rows.ForeignDeclaration)),
  )
  assert_true(
    native_relation_file_capture_limits(
      declaration, other_requirement, acquisition, selection, limits,
    )
    is Err(Row(@rows.ForeignDeclaration)),
  )
  assert_true(
    native_relation_file_capture_limits(
      declaration,
      requirement,
      acquisition,
      { ..selection, resource: "wrong", },
      limits,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    native_relation_file_capture_limits(
      declaration,
      requirement,
      acquisition,
      selection,
      { ..limits, page: { ..limits.page, max_bytes: 0, }, },
    )
    is Err(InvalidInput),
  )
}

///|
#cfg(target="native")
test "relation file resource-only preflight preserves mapping and selection refusals" {
  let (declaration, requirement, acquisition) = capture_fixture_logical()
  let selection : NativeRelationFileSelection = {
    directory: "/never-opened",
    name: "rows.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let limits = capture_fixture_limits()
  let target = @rows.row_source_target(declaration, requirement).unwrap()
  let source_ref = @planning.query_requirement_source(requirement).0
  let view = @rows.row_declaration_view(declaration, source_ref).unwrap()
  assert_eq(view.resource, target.0)
  assert_eq(view.fields, target.1)
  assert_true(
    native_relation_file_capture_limits(
      declaration, requirement, acquisition, selection, limits,
    )
    is Ok(_),
  )
  // Positive limits are still insufficient for the original mapping. The
  // resource-only projection must not skip its original bounded validation.
  assert_true(
    native_relation_file_capture_limits(
      declaration,
      requirement,
      acquisition,
      selection,
      { ..limits, page: { ..limits.page, max_nodes: 1, }, },
    )
    is Err(Mapping(_)),
  )
  // A wrong selected resource remains the earlier refusal even when mapping
  // would also fail. This quote never opens the selected file.
  assert_true(
    native_relation_file_capture_limits(
      declaration,
      requirement,
      acquisition,
      { ..selection, resource: "other", },
      { ..limits, page: { ..limits.page, max_nodes: 1, }, },
    )
    is Err(ForeignOriginal),
  )
}

///|
test "Source caller preparation inventory matches independent constructor vectors" {
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "records.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let limits = capture_fixture_limits()
  // Independently expanded original mapping recipes plus the named Source
  // control frontier. Expected values are not emitted by the product helper.
  // The mapping acquisition selector and the caller's Query/whole-Source
  // selector each retain one header, reference and scalar: +2H/+2R/+2S.
  // At the existing 16/8/8-byte tariff this adds 64 bytes; neither selector
  // owns text/wire or changes the preceding inventory-evaluation frontier.
  // Indexed admission retains one path-depth word per node, both for the
  // cumulative decode and for each of the max_nodes + 1 reader minima.
  // Managed input additionally borrows its original read, selected capacity
  // and provider in the same selector: +3R, or 24 bytes, in every vector.
  for
    (page, path_count, key_count, h, r, s, text, wire, bytes, evaluator_bytes) in [
      (
        @rows.RowPageLimits::{
          max_bytes: 1,
          max_nodes: 1,
          max_depth: 1,
          max_rows: 1,
        },
        1,
        0,
        4930L,
        4278L,
        13396L,
        997L,
        297L,
        222563L,
        23832L,
      ),
      (
        @rows.RowPageLimits::{
          max_bytes: 8192,
          max_nodes: 512,
          max_depth: 8,
          max_rows: 2,
        },
        1,
        0,
        250530L,
        590744L,
        1583556L,
        836435L,
        8488L,
        23084238L,
        23832L,
      ),
      (
        @rows.RowPageLimits::{
          max_bytes: 65536,
          max_nodes: 8192,
          max_depth: 32,
          max_rows: 100,
        },
        16,
        16,
        3937966L,
        9394548L,
        18070412L,
        6874451L,
        65832L,
        296541870L,
        26312L,
      ),
    ] {
    let selected = {
      ..selection,
      items_path: Array::make(path_count, "items"),
      key_path: if key_count == 0 {
        None
      } else {
        Some(Array::make(key_count, "key"))
      },
    }
    let actual = native_relation_file_caller_preparation_inventory(selected, {
      ..limits,
      page,
    }).unwrap()
    // The projected parser adds 5H, 15R and 9W to the fixed controls,
    // plus three references per configured depth and three words per frame.
    // The mapping parser takes the node bound as its depth. Each reader
    // minimum takes one node and one configured level, hence two frames.
    let nodes = page.max_nodes.to_int64()
    let reader_minima = nodes + 1L
    let parser_headers = 5L * (1L + reader_minima)
    let parser_refs = 15L + 3L * nodes + 18L * reader_minima
    let parser_words = 9L + 3L * (nodes + 1L) + 15L * reader_minima
    assert_eq(actual.record_headers, h + parser_headers)
    assert_eq(actual.reference_slots, r + parser_refs)
    assert_eq(actual.scalar_words, s + parser_words)
    assert_eq(actual.owned_utf16_units, text)
    assert_eq(actual.owned_wire_bytes, wire)
    assert_eq(
      @execution.preparation_representation_cost(actual).unwrap(),
      bytes + 16L * parser_headers + 8L * (parser_refs + parser_words),
    )
    assert_eq(
      @execution.preparation_representation_cost(
        native_relation_file_caller_preparation_evaluation_inventory(selected),
      ).unwrap(),
      evaluator_bytes,
    )
  }
  // Managed constructor DATA can quote above the standalone byte envelope.
  // The public component guard still refuses that profile before execution.
  let quoted_bytes = {
    ..limits,
    page: { max_bytes: 65537, max_nodes: 8192, max_depth: 32, max_rows: 100, },
  }
  assert_false(native_relation_file_input_valid(selection, quoted_bytes))
  assert_true(
    native_relation_file_caller_preparation_inventory(selection, quoted_bytes)
    is Some(_),
  )
  for
    page in [
      @rows.RowPageLimits::{
        max_bytes: 65536,
        max_nodes: 8193,
        max_depth: 32,
        max_rows: 100,
      },
      @rows.RowPageLimits::{
        max_bytes: 65536,
        max_nodes: 8192,
        max_depth: 33,
        max_rows: 100,
      },
      @rows.RowPageLimits::{
        max_bytes: 65536,
        max_nodes: 8192,
        max_depth: 32,
        max_rows: 0,
      },
    ] {
    assert_true(
      native_relation_file_caller_preparation_inventory(selection, {
        ..limits,
        page,
      })
      is None,
    )
  }
  assert_true(
    native_relation_file_caller_preparation_inventory(
      { ..selection, items_path: Array::make(17, "items"), },
      limits,
    )
    is None,
  )
  assert_true(
    native_relation_file_caller_preparation_inventory(
      { ..selection, key_path: Some(Array::make(17, "key")), },
      limits,
    )
    is None,
  )
}

///|
// Pure original-provider quote; no file, physical Account or Run admission.
#cfg(target="native")
test "Native target Text response backing keeps original guards and maximum" {
  let declaration = @rows.generate_row_declaration(
    "native-text-target",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [
          { name: "id", value_type: "string", nullable: false, },
          { name: "value", value_type: "string", nullable: true, },
        ],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
  ).unwrap()
  let limits : NativeRelationFileLimits = {
    page: { max_bytes: 1048576, max_nodes: 8192, max_depth: 32, max_rows: 100, },
    max_work: 1000000,
    chunk_bytes: 16384,
    diagnostic_ceiling: 256,
  }
  let provider = prepare_native_relation_file_provider(
    declaration,
    {
      directory: "/fixture",
      name: "records.json",
      resource: "records",
      items_path: ["items"],
      key_path: None,
      primary_identity: "id",
    },
    limits,
    response_measured=true,
  ).unwrap()
  let contract = @rows.relation_document_prepared_contract(
    provider.prepared_contract,
  )
  assert_eq(file_capture_text_contract_nodes(contract), Some(3))
  let initial = native_relation_file_target_read_io_capacity(
    provider,
    1,
    response_bytes=Some(0),
  ).unwrap()
  let actual = native_relation_file_target_read_io_capacity(
    provider,
    1,
    response_bytes=Some(64),
  ).unwrap()
  let maximum = native_relation_file_target_read_io_capacity(provider, 1).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(initial) <=
    @execution.execution_capacity_retained_bytes(actual),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(actual) <
    @execution.execution_capacity_retained_bytes(maximum),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(actual) <=
    @execution.execution_capacity_execution_bytes(maximum),
  )
  assert_eq(provider.limits.page.max_bytes, 1048576)
  assert_eq(provider.limits.page.max_nodes, 8192)
  assert_eq(provider.limits.page.max_depth, 32)
  assert_true(native_relation_file_target_read_io_capacity(provider, 0) is None)
  assert_true(
    native_relation_file_target_read_io_capacity(provider, 8193) is None,
  )
  assert_true(
    native_relation_file_target_read_io_capacity(
      provider,
      1,
      response_bytes=Some(-1),
    )
    is None,
  )
  assert_true(
    native_relation_file_target_read_io_capacity(
      provider,
      1,
      response_bytes=Some(1048577),
    )
    is None,
  )
}
