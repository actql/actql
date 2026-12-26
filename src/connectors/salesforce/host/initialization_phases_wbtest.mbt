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
  let observation = sf_initialization_construction_capacity(
    [251217],
    [describe_nodes],
    334956,
    observation_units,
    [7],
    984,
    10,
    14,
    describe,
    8000000,
    limits,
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
  // Frozen435d working peaks, independently adjusted for BOTH the Source
  // parser and indexed decoder's distinct active-ancestor Map owners. Their
  // inventories are conservatively co-counted by this existing constructor.
  // Old28020 potential object owners in each become
  // at most32 live object frames. Each retired KeyAdmission/Map owner is
  //8H19R21W (entries/growth remain charged):448 bytes at the common tariff.
  let retired_map_owners = describe_nodes.to_int64() - 32L
  let retired_map_bytes = 16L * (8L * retired_map_owners) +
    8L * (19L * retired_map_owners) +
    8L * (21L * retired_map_owners)
  assert_eq(retired_map_bytes, 12538624L)
  // The indexed decoder retains one 8B path-depth word per node. The
  // observation peak co-counts one Describe index and three binding indexes.
  let describe_depth_bytes = 8L * describe_nodes.to_int64()
  let binding_depth_bytes = 8L * 3L * observation_units.to_int64()
  // Each combined Source parse adds the projection controls (5H/15R/9W),
  // three references per configured level and three words per live frame.
  let parser_growth = (depth : Int64) => {
    16L * 5L + 8L * (15L + 3L * depth) + 8L * (9L + 3L * (depth + 1L))
  }
  let binding_parser_growth = 3L * parser_growth(observation_units.to_int64())
  assert_eq(
    peak,
    212287177L -
    2L * retired_map_bytes +
    describe_depth_bytes +
    binding_depth_bytes +
    parser_growth(32L) +
    binding_parser_growth,
  )
  // Declaration skips Describe parsing but still decodes StaticDeclaration
  // JSON:16 envelope nodes +32 for one resource +20 per71 fields. Its
  //1468 possible object owners become64 active frames; all entries stay.
  let export_nodes = 16L + 32L + 20L * declared_fields.to_int64()
  let export_map_owners = export_nodes - 64L
  let export_map_bytes = 16L * (8L * export_map_owners) +
    8L * (19L * export_map_owners) +
    8L * (21L * export_map_owners)
  assert_eq(export_map_bytes, 628992L)
  // Declaration co-counts the export index and the same three binding indexes.
  let export_depth_bytes = 8L * export_nodes
  assert_eq(
    declared,
    38337530L -
    2L * export_map_bytes +
    export_depth_bytes +
    binding_depth_bytes +
    parser_growth(64L) +
    binding_parser_growth,
  )
  println(
    "SF phased peak=\{peak} retained=\{retained} declaration=\{declared} prefix=\{prefix}",
  )
  // Provider + Common Source recovery, then Effect provider recovery. The
  // unchanged closed-constructor caller chooses retained DATA only after
  // actual synchronous return/current checks; failure still owns this peak.
  assert_true(prefix + 2L * (retained + declared) + peak < 536870912L)
  let whole = sf_initialization_construction_capacity(
    [251217],
    [describe_nodes],
    334956,
    observation_units,
    [7],
    984,
    10,
    14,
    describe,
    8000000,
    limits,
  ).unwrap()
  let whole_bytes = @execution.execution_capacity_execution_bytes(whole)
  // Whole uses the Describe-derived1000-field bound, so its export parse
  // has16+32+20*1000=20048 nodes at depth64. The two original decoder
  // Map-owner reductions now let this conservative whole quote fit512MiB;
  // their old excess is no longer a required refusal. Phase/current/failed-child
  // duties remain unchanged, and this logical quote proves no physical ACK.
  let whole_export_owners = 16L + 32L + 20L * 1000L - 64L
  let whole_export_delta = (16L * 8L + 8L * 19L + 8L * 21L) *
    whole_export_owners
  assert_true(prefix / 2L + whole_bytes <= 536870912L)
  assert_true(
    prefix / 2L + whole_bytes + 2L * (retired_map_bytes + whole_export_delta) >
    536870912L,
  )
}

///|
test "Salesforce phased retained metadata covers dense reference arrays and primitive strings" {
  // Up to 1000 fields can retain a much larger total ReferenceTo inventory.
  // Count each primitive String and all three reference-array copy roles;
  // neither one slot per field nor retained UTF16 contents alone covers them.
  let nodes = 300000L
  let retained = sf_initialization_metadata_retained(1000L, nodes, 2000000L).unwrap()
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
