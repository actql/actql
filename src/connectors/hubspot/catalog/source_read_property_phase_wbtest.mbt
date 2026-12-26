///|
// Same Properties parser, native projection and Catalog family as Source
// initialization. This path only rechecks the original: no ObjectSchemaWire,
// row ValueNode forest, row-wire writer or Host row JSON.parse is constructed.
fn source_property_recheck_construction_capacity(
  limits : PropertyLimits,
  bytes : Int32,
) -> @execution.ExecutionCapacity? {
  source_property_recheck_capacity_with_geometry(limits, bytes, None)
}

///|
fn source_property_recheck_capacity_with_geometry(
  limits : PropertyLimits,
  bytes : Int32,
  geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  @installed_effect.option_observation_capacity(
    bytes,
    limits.max_name_units,
    limits.catalog_limits(),
    geometry,
  )
}

///|
fn response_metadata_limits() -> PropertyLimits {
  {
    max_bytes: 524288,
    max_nodes: 65536,
    max_depth: 32,
    max_properties: 256,
    max_name_units: 6003,
  }
}

///|
test "HubSpot property recheck bounds sequential key scratch before native metadata" {
  let metadata = response_metadata_limits()
  // New authored enum/Unicode metadata, not a real account or retained body.
  // Unknown fields still traverse the original full parser/admission path.
  let descriptions = String::make(20000, 'x')
  let properties = Array::makei(16, index => {
    "{\"name\":\"phase_" +
    index.to_string() +
    "\",\"type\":\"enumeration\",\"fieldType\":\"select\",\"options\":[" +
    "{\"value\":\"caf\\u00e9\"},{\"value\":\"e\\u0301\"}]," +
    "\"e\\u0301\":{\"description\":\"" +
    descriptions +
    "\"}}"
  })
  let body = @utf8.encode("{\"results\":[" + properties.join(",") + "]}")
  assert_true(body.length() > 320000 && body.length() < metadata.max_bytes)
  let quote = source_property_recheck_construction_capacity(
    metadata,
    body.length(),
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(quote)
  let execution = @execution.execution_capacity_execution_bytes(quote)
  println(
    "HubSpot new enum/Unicode body=\{body.length()} phase-peak=\{retained}",
  )
  // This is a fixed component residual, not a new installed policy or a grant.
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 16,
    holdings: 16,
    transfer_bytes: 1000000L,
    retained_bytes: 268435456L,
    execution_bytes: 268435456L,
  }).unwrap()
  let reservation = match
    @resources.reserve_capacity(ledger, retained, execution) {
    Ok(value) => value
    Err(_) =>
      fail("Sequential metadata constructor exceeds fixed component residual")
  }
  let original = project_properties(body, "companies", metadata).unwrap()
  recheck_property_catalog(original, original, metadata.max_properties).unwrap()
  assert_eq(property_names(original).length(), 16)
  @resources.settle_capacity(ledger, reservation).unwrap()
  // Preserve BOTH constructor envelopes, rather than dropping parser scratch.
  let n = Int32::min(body.length(), metadata.max_nodes)
  let parsed = @execution.preparation_indexed_json_parse_units(
    body.length(),
    n,
    metadata.max_depth,
    true,
  ).unwrap()
  let projection = @execution.preparation_collection_units(
    @installed_effect.option_catalog_projection(n, metadata.max_properties).unwrap(),
  )
  assert_true(
    retained >= @execution.preparation_representation_cost(parsed).unwrap(),
  )
  assert_true(
    retained >= @execution.preparation_representation_cost(projection).unwrap(),
  )
  let short = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 16,
    holdings: 16,
    transfer_bytes: 1000000L,
    retained_bytes: retained - 1L,
    execution_bytes: execution,
  }).unwrap()
  assert_true(@resources.reserve_capacity(short, retained, execution) is Err(_))
  // Key normalization and duplicate failure remain active inside unknown data.
  let duplicate = @utf8.encode(
    "{\"results\":[],\"unselected\":{\"\\u00e9\":0,\"e\\u0301\":1}}",
  )
  assert_true(project_properties(duplicate, "companies", metadata) is Err(_))
  let tiny = { ..metadata, max_nodes: 8, }
  assert_true(
    project_properties(body, "companies", tiny) is Err(BudgetExceeded),
  )
}

///|
test "HubSpot property parser phase remains funded at full response bound" {
  let metadata = response_metadata_limits()
  // At the full response bound the parser phase dominates. Always subtracting
  // scratch would underfund that phase, even though the enum body fits.
  let largest = source_property_recheck_construction_capacity(
    metadata,
    metadata.max_bytes,
  ).unwrap()
  let largest_parser = @execution.preparation_indexed_json_parse_units(
    metadata.max_bytes,
    metadata.max_nodes,
    metadata.max_depth,
    true,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(largest) >=
    @execution.preparation_representation_cost(largest_parser).unwrap(),
  )
  assert_true(
    source_property_recheck_construction_capacity(metadata, 0) is Some(_),
  )
}
