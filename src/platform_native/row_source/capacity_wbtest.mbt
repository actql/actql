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
test "Prepared File provider quotes its exact ordered projection" {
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
    declaration, selection, limits,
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
    measure_flat_read=true,
  ).unwrap()
  let full = prepare_native_relation_file_provider(
    declaration, selection, limits,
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
test "Source caller preparation covers mapping work within the selected span" {
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "records.json",
    resource: "records",
    items_path: ["items"],
    key_path: None,
    primary_identity: "id",
  }
  let limits = capture_fixture_limits()
  let max_evaluation = @execution.preparation_representation_cost(
    native_relation_file_caller_evaluation_maximum_inventory(),
  ).unwrap()
  let mut prior_work = 0L
  for
    (page, selected) in [
      (
        @rows.RowPageLimits::{
          max_bytes: 1,
          max_nodes: 1,
          max_depth: 1,
          max_rows: 1,
        },
        selection,
      ),
      (
        @rows.RowPageLimits::{
          max_bytes: 8192,
          max_nodes: 512,
          max_depth: 8,
          max_rows: 2,
        },
        selection,
      ),
      (
        @rows.RowPageLimits::{
          max_bytes: 65536,
          max_nodes: 8192,
          max_depth: 32,
          max_rows: 100,
        },
        {
          ..selection,
          items_path: Array::make(16, "items"),
          key_path: Some(Array::make(16, "key")),
        },
      ),
    ] {
    let mapping = @rows.relation_document_mapping_construction_inventory(page).unwrap()
    let actual = native_relation_file_caller_preparation_inventory(selected, {
      ..limits,
      page,
    }).unwrap()
    // Caller controls add working records to the same mapping without copying
    // that mapping's text or original wire.
    assert_true(actual.record_headers > mapping.record_headers)
    assert_true(actual.reference_slots > mapping.reference_slots)
    assert_true(actual.scalar_words > mapping.scalar_words)
    assert_eq(actual.owned_utf16_units, mapping.owned_utf16_units)
    assert_eq(actual.owned_wire_bytes, mapping.owned_wire_bytes)
    let work = @execution.preparation_representation_cost(actual).unwrap()
    assert_true(work > prior_work)
    prior_work = work
    assert_true(
      @execution.preparation_representation_cost(
        native_relation_file_caller_preparation_evaluation_inventory(selected),
      ).unwrap() <=
      max_evaluation,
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

///|
test "managed File Query funds the parsed document before the measured projection" {
  let original = capture_fixture_limits()
  let provider = prepare_native_relation_file_provider(
    capture_fixture_declaration(),
    {
      directory: "/fixture",
      name: "rows.json",
      resource: "records",
      items_path: ["items"],
      key_path: None,
      primary_identity: "id",
    },
    {
      ..original,
      page: { ..original.page, max_bytes: 1048576, },
      max_work: 16777216,
    },
    measure_flat_read=true,
  ).unwrap()
  let read = @local.installed_projected_file_input_policy(provider.limits.page)
  let (selected, limits) = provider
    .query_read(10001, max_bytes=read.page.max_bytes)
    .unwrap()
  assert_eq(limits.page.max_bytes, read.page.max_bytes)
  assert_true(limits.page.max_bytes > provider.limits.page.max_bytes)
  let extent = 2677854
  let transport = file_projected_read_capacity(selected, extent).unwrap()
  let parser = selected
    .measured_response_capacity(
      extent,
      projection=Some(
        file_query_projection_minimum(selected.prepared_contract, limits.page),
      ),
      measured_transport_bytes=Some(extent),
    )
    .unwrap()
  let policy_memory = read.page.max_bytes.to_int64()
  assert_true(
    @execution.execution_capacity_execution_bytes(transport) < policy_memory,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(parser) > policy_memory,
  )
  assert_eq(
    file_capture_metadata_capacity(
      selected.selection,
      limits,
      prepared_provider=Some(selected),
    ),
    file_capture_metadata_capacity(
      provider.selection,
      provider.limits,
      prepared_provider=Some(provider),
    ),
  )

  assert_eq(limits.page.max_nodes, limits.max_work)
  let rows = Array::makei(10001, index => {
    "{\"id\":\"" + index.to_string() + "\",\"value\":" + index.to_string() + "}"
  })
  let body = @utf8.encode("{\"items\":[" + rows.join(",") + "]}")
  let first = selected
    .measured_response_capacity(
      body.length(),
      measured_transport_bytes=Some(body.length()),
      projection=Some(
        file_query_projection_minimum(selected.prepared_contract, limits.page),
      ),
    )
    .unwrap()
  let document = @rows.admit_relation_document(
    body,
    limits.page,
    limits.max_work,
  ).unwrap()
  let (count, observed) = @rows.relation_document_query_projection_shape(
    document,
    ["items"],
  ).unwrap()
  assert_eq(count, 10001)
  let measured = selected
    .query_projection_page(body.length(), count, observed.nodes)
    .unwrap()
  let decoded_text : @rows.RelationDocumentProjectionText = {
    largest: observed.largest_string_bytes,
    total: observed.total_string_bytes,
  }
  let second = selected
    .measured_response_capacity(
      body.length(),
      measured_transport_bytes=Some(body.length()),
      projection=Some(measured),
      decoded_text=Some(decoded_text),
      admitted_nodes=Some(observed.nodes),
    )
    .unwrap()
  let retired = file_provider_completed_query_capacity(
    selected,
    body.length(),
    measured_projection=Some(measured),
    decoded_text=Some(decoded_text),
  ).unwrap()
  let unfocused = selected.measured_response_capacity(body.length()).unwrap()
  let first_bytes = @execution.execution_capacity_retained_bytes(first)
  let second_bytes = @execution.execution_capacity_retained_bytes(second)
  assert_true(
    @execution.execution_capacity_retained_bytes(selected.capacity()) <
    first_bytes,
  )
  assert_true(first_bytes < second_bytes)
  assert_true(
    @execution.execution_capacity_retained_bytes(retired) < second_bytes,
  )
  assert_true(
    second_bytes < @execution.execution_capacity_retained_bytes(unfocused),
  )
  assert_true(
    second_bytes +
    @execution.execution_capacity_execution_bytes(selected.capacity()) <
    512L * 1024L * 1024L,
    msg="File Query: input=\{body.length()}, nodes=\{observed.nodes}, raw=\{first_bytes}, projection=\{second_bytes}, full=\{@execution.execution_capacity_retained_bytes(unfocused)}",
  )
}

///|
test "installed File provider keeps quoted paths when caller changes its input" {
  let selection : NativeRelationFileSelection = {
    directory: "/fixture",
    name: "records.json",
    resource: "records",
    items_path: ["items"],
    key_path: Some(["id"]),
    primary_identity: "id",
  }
  let provider = prepare_native_relation_file_provider(
    capture_fixture_declaration(),
    selection,
    capture_fixture_limits(),
  ).unwrap()
  selection.items_path.push("unquoted-child")
  selection.key_path.unwrap().push("unquoted-key")
  assert_eq(provider.selection.items_path, ["items"])
  assert_eq(provider.selection.key_path, Some(["id"]))
  assert_eq(selection.items_path, ["items", "unquoted-child"])
  assert_eq(selection.key_path, Some(["id", "unquoted-key"]))
}
