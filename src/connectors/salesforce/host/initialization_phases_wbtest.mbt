///|
test "Salesforce phased recovery keeps full failed peak and only closed metadata after success" {
  let describe : @catalog.DescribeLimits = {
    max_bytes: 4000000,
    max_nodes: 400000,
    max_depth: 32,
    max_fields: 1000,
    max_name_units: 200000,
  }
  let limits : @catalog.DeclarationLimits = {
    max_bytes: 4000000,
    max_nodes: 400000,
    max_depth: 64,
  }
  // Exact nonsecret original extents. Two identity/load text reads alone
  // retain 13 text units and one wire byte per original publication byte.
  let prefix = 2L * (337472L + 337865L) * (13L * 8L + 1L)
  let describe_nodes = 28020
  let observation_units = 984
  let observation = @installed_effect.referenced_catalog_capacity(
    [251217],
    [describe_nodes],
    334956,
    observation_units,
    [7],
    984,
    10,
    14,
    referenced_fields(describe),
    8000000,
    declaration_output(limits),
    phase=Observation,
  ).unwrap()
  let declared_fields = 71
  let declaration = initialization_declaration_construction_capacity(
    [declared_fields, 2500],
    observation_units,
    [7],
    984,
    10,
    14,
    describe,
    8000000,
    limits,
  ).unwrap()
  let peak = @execution.execution_capacity_execution_bytes(observation)
  let retained = @execution.execution_capacity_retained_bytes(observation)
  let declared = @execution.execution_capacity_execution_bytes(declaration)
  assert_true(retained < peak)
  assert_true(
    @execution.execution_capacity_retained_bytes(declaration) < declared,
  )
  // The observation owns its complete Describe decode while building
  // retained metadata. Declaration builds the accepted fields without that
  // same response, and the existing recovery caller retains only the closed
  // metadata when advancing between these peaks.
  let describe_decode = @execution.preparation_representation_cost(
    @execution.preparation_indexed_json_parse_units(
      251217,
      describe_nodes,
      describe.max_depth,
      true,
    ).unwrap(),
  ).unwrap()
  assert_true(peak >= retained + describe_decode)
  assert_true(declared < peak)
  // Provider and Common Source recovery, then Effect provider recovery.
  assert_true(prefix + 2L * (retained + declared) + peak <= 536870912L)
  let whole = @installed_effect.referenced_catalog_capacity(
    [251217],
    [describe_nodes],
    334956,
    observation_units,
    [7],
    984,
    10,
    14,
    referenced_fields(describe),
    8000000,
    declaration_output(limits),
  ).unwrap()
  let whole_bytes = @execution.execution_capacity_execution_bytes(whole)
  assert_true(whole_bytes >= peak)
  assert_true(prefix / 2L + whole_bytes <= 536870912L)
}

///|
test "Salesforce phased retained metadata covers dense reference arrays and primitive strings" {
  // Up to 1000 fields can retain a much larger total ReferenceTo inventory.
  // Count each primitive String and all three reference-array copy roles;
  // neither one slot per field nor retained UTF16 contents alone covers them.
  let nodes = 300000L
  let retained = @installed_effect.referenced_metadata_retained(
    1000L, nodes, 2000000L,
  ).unwrap()
  assert_true(retained.record_headers >= nodes)
  assert_true(retained.reference_slots >= 3L * nodes)
  assert_true(retained.scalar_words >= nodes)
  assert_eq(retained.owned_utf16_units, 2000000L)
}

///|
test "Salesforce declaration dimensions keep full raw forest before tight writer refusal" {
  let describe : @catalog.DescribeLimits = {
    max_bytes: 4000000,
    max_nodes: 400000,
    max_depth: 32,
    max_fields: 1000,
    max_name_units: 200000,
  }
  let tiny : @catalog.DeclarationLimits = {
    max_bytes: 1,
    max_nodes: 1,
    max_depth: 1,
  }
  let one = initialization_declaration_construction_capacity(
    [1, 2],
    984,
    [7],
    984,
    10,
    14,
    describe,
    8000000,
    tiny,
  ).unwrap()
  let many = initialization_declaration_construction_capacity(
    [71, 2500],
    984,
    [7],
    984,
    10,
    14,
    describe,
    8000000,
    tiny,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(many) >
    @execution.execution_capacity_execution_bytes(one),
  )
  for dimensions in [[1], [1001, 2], [-1, 2], [1, -1], [1, 4000001]] {
    assert_true(
      initialization_declaration_construction_capacity(
        dimensions,
        984,
        [7],
        984,
        10,
        14,
        describe,
        8000000,
        tiny,
      )
      is None,
    )
  }
}
