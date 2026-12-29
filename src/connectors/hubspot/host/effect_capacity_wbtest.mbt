///|
// The production described-record composer supplies the COMPLETE child:
// received HTTP backing + the original Core-selected secret bound + metadata.
// Other recipe inputs below cannot grant this child any surrounding allowance.
fn hubspot_full_metadata_response_quote(
  metadata : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity {
  let zero = @execution.execution_capacity(0L, 0L).unwrap()
  @local.installed_described_effect_recipe_capacities(
    Some([
      (zero, None, None),
      (zero, None, None),
      (zero, None, None),
      (metadata, None, None),
    ]),
    Some([zero, zero, zero]),
    256,
    16,
    4,
    128,
    8,
    2,
    64,
    32,
    true,
    16,
    32,
    16,
    524288,
    @local.installed_source_reader_policy()[0],
    7,
    16384,
    256,
    64,
    4,
    0L,
    response_buffer=Chunked(16384),
    metadata_on_child=true,
    metadata_occurrences=6,
    target_occurrences=12,
    target_on_child=true,
    host_input_bytes=Some(0),
  ).unwrap()[7]
}

///|
test "portable HubSpot Catalog quantities preserve the Core staged extent bound" {
  // Producer -> full receive/secret/metadata composer -> existing Common
  // staged-extent contract. No JS Resource admission, IO or cleanup ACK.
  let limits : @catalog.PropertyLimits = {
    max_bytes: 8192,
    max_nodes: 4096,
    max_depth: 32,
    max_properties: 64,
    max_name_units: 4096,
  }
  let initial = hubspot_full_metadata_response_quote(
    @catalog.effect_metadata_construction_capacity(0, 9, limits).unwrap(),
  )
  let full = hubspot_full_metadata_response_quote(
    @catalog.effect_metadata_construction_capacity(8192, 9, limits).unwrap(),
  )
  let extent = (capacity : @execution.ExecutionCapacity) => {
    @local.prepare_installed_effect_operation_extent(
      "properties", capacity, 17L, true,
    ).unwrap()
  }
  let initial_extent = extent(initial)
  let full_extent = extent(full)
  let staged = @local.prepare_installed_effect_staged_extent(
    initial_extent, full_extent,
  ).unwrap()
  assert_eq(@local.installed_effect_operation_extent_transfer(staged), 17L)
  assert_true(@local.installed_effect_operation_extent_physical(staged))
  assert_true(
    @local.prepare_installed_effect_staged_extent(staged, full_extent)
    is Err(Unsupported),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(
      @local.installed_effect_operation_extent_capacity(staged),
    ),
    @execution.execution_capacity_retained_bytes(initial),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(
      @local.installed_effect_operation_extent_capacity(staged),
    ),
    @execution.execution_capacity_execution_bytes(initial),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(full) >
    @execution.execution_capacity_execution_bytes(initial),
  )
  assert_true(
    @local.prepare_installed_effect_staged_extent(full_extent, initial_extent)
    is Err(Unsupported),
  )
  // Each dimension remains mandatory, independently of the other full bound.
  let short_r = @execution.execution_capacity(
    @execution.execution_capacity_retained_bytes(initial) - 1L,
    @execution.execution_capacity_execution_bytes(full),
  ).unwrap()
  let short_e = @execution.execution_capacity(
    @execution.execution_capacity_retained_bytes(initial),
    @execution.execution_capacity_execution_bytes(initial) - 1L,
  ).unwrap()
  for short in [short_r, short_e] {
    assert_true(
      @local.prepare_installed_effect_staged_extent(
        initial_extent,
        extent(short),
      )
      is Err(Unsupported),
    )
  }
}

///|
test "discarded HubSpot recipe keeps actual HTTP secret and live Reader carriers while initial peak remains full" {
  let limits : @catalog.PropertyLimits = {
    max_bytes: 524288,
    max_nodes: 65536,
    max_depth: 32,
    max_properties: 256,
    max_name_units: 6003,
  }
  let native = @catalog.effect_metadata_construction_capacity(4096, 9, limits).unwrap()
  let reader = @catalog.effect_metadata_disposed_construction_capacity().unwrap()
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let full = hubspot_full_metadata_response_quote(native)
  let remaining = hubspot_full_metadata_response_quote(reader)
  let raw = hubspot_full_metadata_response_quote(empty)
  assert_true(
    @execution.execution_capacity_retained_bytes(remaining) >
    @execution.execution_capacity_retained_bytes(raw),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(full) -
    @execution.execution_capacity_retained_bytes(remaining),
    @execution.execution_capacity_retained_bytes(native) -
    @execution.execution_capacity_retained_bytes(reader),
  )
  let original = @local.prepare_installed_effect_operation_extent(
    "schema-after", full, 7L, true,
  ).unwrap()
  let bound = @local.prepare_installed_effect_discarded_projection_extent(
    original, remaining,
  ).unwrap()
  assert_true(
    @local.installed_effect_operation_response_backing_fits(
      bound,
      524288,
      16384,
      response_buffer=Chunked(16384),
    ),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(
      @local.installed_effect_operation_extent_capacity(bound),
    ),
    @execution.execution_capacity_retained_bytes(full),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(
      @local.installed_effect_operation_extent_capacity(bound),
    ),
    @execution.execution_capacity_execution_bytes(full),
  )
}

///|
test "full HubSpot metadata quotes preserve the actual bounded parser and original response" {
  let property_limits : @catalog.PropertyLimits = {
    max_bytes: 524288,
    max_nodes: 65536,
    max_depth: 32,
    max_properties: 256,
    max_name_units: 6003,
  }
  let metadata = @catalog.effect_metadata_construction_capacity(
    0, 9, property_limits,
  ).unwrap()
  let initial = hubspot_full_metadata_response_quote(metadata)
  // Current shared HTTP retention owns two body views and only returned
  // header pairs; completed parser dictionaries are not retained outputs.
  let receive = @local.installed_effect_http_response_construction_capacity(
    524288,
    16384,
    response_buffer=Chunked(16384),
  ).unwrap()
  let secret = @local.installed_source_reader_policy()[0].to_int64()
  // Independent Credential roles: three text/view headers, token/header
  // strings and two encoded views. Use shared units, not a byte price or the
  // composite value under test. Constructor-only secret wire remains in E.
  let secret_retained = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 3L * secret + 2L * 7L,
    owned_wire_bytes: 2L * (secret + 7L),
  }).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(initial),
    @execution.execution_capacity_retained_bytes(receive) +
    secret_retained +
    @execution.execution_capacity_retained_bytes(metadata),
  )
  // Independent large input with two unknown-field layouts exercises the
  // same bounded parser and projection for the observed response.
  let properties = Array::makei(245, index => {
    "{\"name\":\"field_" +
    index.to_string() +
    "\",\"type\":\"string\",\"fieldType\":\"text\",\"description\":\"" +
    String::make(1050, 'x') +
    "\",\"shape\":[" +
    Array::make(
      if index % 2 == 0 {
        11
      } else {
        12
      },
      "{\"a\":0,\"b\":0,\"c\":0,\"d\":0,\"e\":0}",
    ).join(",") +
    "]}"
  })
  let body = @utf8.encode("{\"results\":[" + properties.join(",") + "]}")
  let path = "/crm/v3/properties/companies"
  let prepared_source = @catalog.prepare_property_response_source(
    body, path, "companies", property_limits,
  )
  let data = @catalog.property_response_source_geometry_data(prepared_source)
  let geometry = @catalog.property_response_source_geometry(prepared_source).unwrap()
  assert_eq(geometry.input_bytes, body.length())
  assert_true(geometry.input_bytes <= property_limits.max_bytes)
  assert_true(geometry.node_upper <= property_limits.max_nodes)
  assert_true(geometry.depth_upper <= property_limits.max_depth)
  let observed_metadata = @catalog.effect_metadata_observed_construction_capacity(
    body.length(),
    9,
    property_limits,
    data,
  ).unwrap()
  let selected = hubspot_full_metadata_response_quote(observed_metadata)
  let retained = @execution.execution_capacity_retained_bytes(selected)
  let execution = @execution.execution_capacity_execution_bytes(selected)
  assert_eq(
    retained,
    @execution.execution_capacity_retained_bytes(receive) +
    secret_retained +
    @execution.execution_capacity_retained_bytes(observed_metadata),
  )
  assert_true(
    execution >=
    @execution.execution_capacity_execution_bytes(receive) +
    @execution.execution_capacity_execution_bytes(observed_metadata),
  )
  assert_true(
    execution > @execution.execution_capacity_execution_bytes(initial),
  )
  let catalog = @catalog.consume_property_response_source(
    prepared_source, path, body,
  ).unwrap()
  @catalog.recheck_property_catalog(catalog, catalog, 256).unwrap()
  @catalog.retire_property_response_source(prepared_source)
  assert_true(
    @catalog.property_response_source_geometry(prepared_source) is None,
  )
  assert_true(
    @catalog.consume_property_response_source(prepared_source, path, body)
    is Err(_),
  )
}
