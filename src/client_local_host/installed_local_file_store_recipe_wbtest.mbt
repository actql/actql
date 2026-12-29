///|
fn local_file_store_recipe_fixture(
  native_bytes~ : Int64 = 6000L,
  components~ : Int32 = 128,
  window~ : Int32 = 65536,
  body~ : Int32 = 100000,
  request~ : Int32 = 100000,
  body_geometry~ : (Int32, Int32) = (10000, 16),
  preview_geometry~ : (Int32, Int32, Int32) = (1000000, 100000, 64),
  recovery~ : Int32 = 100000,
  control_wire~ : Int32? = None,
  control_response~ : Int32? = None,
) -> Result[
  InstalledLocalFileStoreRecipeCapacity,
  ClientInstalledManagedRunIssue,
] {
  installed_local_file_store_recipe_capacities(
    body,
    body_geometry.0,
    body_geometry.1,
    preview_geometry.0,
    preview_geometry.1,
    preview_geometry.2,
    request,
    recovery,
    65536,
    1000000,
    512,
    16,
    native_bytes,
    4096,
    1024,
    components,
    130,
    window,
    control_wire_bytes=control_wire,
    control_response_bytes=control_response,
  )
}

///|
test "Local STORE quote retains actual native descriptor multiplicity and one read window" {
  let original = local_file_store_recipe_fixture().unwrap()
  for
    capacity in [
      original.capture_fixed,
      original.capture_row,
      original.request,
      original.physical,
      original.application_controls,
    ] {
    let retained = @execution.execution_capacity_retained_bytes(capacity)
    assert_true(retained > 0L)
    assert_true(
      @execution.execution_capacity_execution_bytes(capacity) >= retained,
    )
  }
  let larger = local_file_store_recipe_fixture(native_bytes=6001L).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(larger.physical) -
    @execution.execution_capacity_retained_bytes(original.physical),
    129L,
  )
  let window = local_file_store_recipe_fixture(window=65537).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(window.physical),
    @execution.execution_capacity_retained_bytes(original.physical),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(window.physical) -
    @execution.execution_capacity_execution_bytes(original.physical),
    1L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(original.effect_id),
    0L,
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(original.grant_workspace),
    0L,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(original.grant_workspace) > 0L,
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(original.project_workspace),
    0L,
  )
  // The existing projected Host tree/text remains in controlsPerRow. Only
  // its one CanonicalWireBytes constructor domain (8B/byte) is selected here.
  assert_eq(
    @execution.execution_capacity_execution_bytes(original.project_workspace),
    524288L,
  )
}

///|
test "Local Grant proof population is retained once while its native selector owns scratch only" {
  let grant = local_file_store_grant_capacity().unwrap()
  // Issuer proof/value/carrier, later authorization and use-id header:
  // H5/R7/W2, plus existing Map entry H4/R11/W13 and 160 UTF16 units.
  // This is independent of any remote Grant parser or signature ceiling.
  assert_eq(@execution.execution_capacity_retained_bytes(grant), 728L)
  assert_eq(@execution.execution_capacity_execution_bytes(grant), 864L)
  for control in [None, Some(1510)] {
    let recipe = local_file_store_recipe_fixture(control_wire=control).unwrap()
    assert_eq(
      @execution.execution_capacity_retained_bytes(recipe.grant_workspace),
      0L,
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(recipe.grant_workspace),
      136L,
    )
  }
}

///|
test "Local footprint targets retain CID and duplicate inventory apart from fixed hash scratch" {
  let target = local_file_store_footprint_target_capacity().unwrap()
  // One String header/word, Array growing slots3R, and the existing Set-key
  // upper (Map entry4H11R13W). The CID is71 ASCII/UTF16 units, not a new copy
  // of the request/path. This is the additional live population per row.
  let expected = @execution.preparation_representation_cost({
    record_headers: 5L,
    reference_slots: 14L,
    scalar_words: 14L,
    owned_utf16_units: 71L,
    owned_wire_bytes: 0L,
  }).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(target), expected)
  assert_eq(@execution.execution_capacity_execution_bytes(target), expected)
  let footprint = installed_effect_opaque_boundary_footprint_capacity(
    "local", "file_collection", 1024,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(footprint), 0L)
  // The fixed hash quote must also exist for an empty member's Set/Array.
  let fixed = @execution.preparation_representation_cost({
    record_headers: 10L,
    reference_slots: 31L,
    scalar_words: 23L,
    owned_utf16_units: 2L * 1024L,
    owned_wire_bytes: 0L,
  }).unwrap()
  assert_true(@execution.execution_capacity_execution_bytes(footprint) > fixed)
  let quoted = local_file_store_recipe_fixture().unwrap()
  let saved = standard_create_saved_control_capacity(1000000, 512, 16).unwrap()
  let projected = local_file_store_json_capacity(65536, 512, 16).unwrap()
  let stored = @execution.execution_capacity_inventory(
    [{ unit: QuotedBytes, count: 1000000L, copies: 3, }],
    [],
    RetainedAlongsideExecution,
  ).unwrap()
  let prior = standard_create_sum_capacities(
    [saved, stored, projected],
    sequential_workspace=true,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(quoted.application_controls) -
    @execution.execution_capacity_retained_bytes(prior),
    expected +
    @execution.execution_capacity_retained_bytes(
      local_file_store_grant_capacity().unwrap(),
    ),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(quoted.application_controls) -
    @execution.execution_capacity_execution_bytes(prior),
    expected +
    @execution.execution_capacity_retained_bytes(
      local_file_store_grant_capacity().unwrap(),
    ),
  )
}

///|
test "Local STORE quote preserves failed input envelope despite smaller accepted request" {
  let smaller = local_file_store_recipe_fixture(request=1000).unwrap()
  let bigger_input = local_file_store_recipe_fixture(request=1000, body=100001).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(bigger_input.request) >
    @execution.execution_capacity_execution_bytes(smaller.request),
  )
  assert_true(
    local_file_store_recipe_fixture(native_bytes=0L) is Err(Unsupported),
  )
  assert_true(
    local_file_store_recipe_fixture(components=131) is Err(Unsupported),
  )
  assert_true(local_file_store_recipe_fixture(window=0) is Err(Unsupported))
  assert_true(
    local_file_store_recipe_fixture(native_bytes=9223372036854775807L)
    is Err(Unsupported),
  )
}

///|
test "Local closed saved codec keeps original response buffers and generic fallback" {
  let bytes = installed_local_file_store_control_wire_bound()
  assert_eq(bytes, 1510)
  let original = local_file_store_recipe_fixture().unwrap()
  let narrow = installed_local_file_store_recipe_capacities(
    100000,
    10000,
    16,
    1000000,
    100000,
    64,
    100000,
    100000,
    65536,
    1000000,
    512,
    16,
    6000L,
    4096,
    1024,
    128,
    130,
    65536,
    control_wire_bytes=Some(bytes),
  ).unwrap()
  for
    (selected, original) in [
      (narrow.capture_fixed, original.capture_fixed),
      (narrow.capture_row, original.capture_row),
      (narrow.request, original.request),
      (narrow.physical, original.physical),
      (narrow.effect_id, original.effect_id),
    ] {
    assert_eq(
      @execution.execution_capacity_retained_bytes(selected),
      @execution.execution_capacity_retained_bytes(original),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(selected),
      @execution.execution_capacity_execution_bytes(original),
    )
  }
  assert_true(
    @execution.execution_capacity_retained_bytes(narrow.application_controls) >=
    2000000L,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(original.application_controls) -
    @execution.execution_capacity_execution_bytes(narrow.application_controls) >
    200000000L,
  )
}

///|
test "Local response receiver backs native copy and rejected single batch overlap with the same closed limit" {
  let bound = 65536
  let general = local_file_store_recipe_fixture(control_wire=Some(1510)).unwrap()
  let selected = local_file_store_recipe_fixture(
    control_wire=Some(1510),
    control_response=Some(bound),
  ).unwrap()
  for
    (selected, original) in [
      (selected.capture_fixed, general.capture_fixed),
      (selected.capture_row, general.capture_row),
      (selected.request, general.request),
      (selected.physical, general.physical),
      (selected.effect_id, general.effect_id),
    ] {
    assert_eq(
      @execution.execution_capacity_retained_bytes(selected),
      @execution.execution_capacity_retained_bytes(original),
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(selected),
      @execution.execution_capacity_execution_bytes(original),
    )
  }
  let difference = 3L * (1000000L - bound.to_int64())
  assert_eq(
    @execution.execution_capacity_retained_bytes(general.application_controls) -
    @execution.execution_capacity_retained_bytes(selected.application_controls),
    difference,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(general.application_controls) -
    @execution.execution_capacity_execution_bytes(selected.application_controls),
    difference,
  )
  let next = local_file_store_recipe_fixture(
    control_wire=Some(1510),
    control_response=Some(bound + 1),
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(next.application_controls) -
    @execution.execution_capacity_retained_bytes(selected.application_controls),
    3L,
  )
  for invalid in [0, -1, 1000001] {
    assert_true(
      local_file_store_recipe_fixture(control_response=Some(invalid))
      is Err(Unsupported),
    )
  }
}

///|
test "Local JS clones retain complete DATA without a nonexistent Source parser" {
  let bytes = 100000
  let nodes = 10000
  let returned = @source.json_tree_retained_construction_extent(
    nodes,
    nodes - 1,
    nodes,
    0,
    bytes.to_int64(),
    keep_spans=false,
  ).unwrap()
  let tree = @execution.preparation_representation_cost({
    record_headers: returned.record_headers,
    reference_slots: returned.reference_slots,
    scalar_words: returned.scalar_words,
    owned_utf16_units: returned.owned_utf16_units,
    owned_wire_bytes: 0L,
  }).unwrap()
  let capacity = local_file_store_json_capacity(bytes, nodes, 16).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(capacity),
    tree + 8L * bytes.to_int64(),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(capacity),
    tree + 16L * bytes.to_int64(),
  )
  // The real Source proposal parser is still a distinct, fully quoted owner.
  let native = installed_standard_host_capture_row_capacity(bytes, nodes, 16).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(native) >
    @execution.execution_capacity_execution_bytes(capacity),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(
      local_file_store_json_capacity(bytes + 1, nodes, 16).unwrap(),
    ) >
    @execution.execution_capacity_execution_bytes(capacity),
  )
  assert_true(local_file_store_json_capacity(0, nodes, 16) is None)
}

///|
fn local_file_store_capacity_bytes(
  capacity : @execution.ExecutionCapacity,
) -> (Int64, Int64) {
  (
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_execution_bytes(capacity),
  )
}

///|
test "Local STORE request wire and node inventory increase the existing quote independently" {
  let baseline = local_file_store_recipe_fixture(request=16384).unwrap()
  let text = local_file_store_recipe_fixture(request=16385).unwrap()
  let nodes = local_file_store_recipe_fixture(
    request=16384,
    body_geometry=(10001, 16),
  ).unwrap()
  let baseline_request = @execution.execution_capacity_retained_bytes(
    baseline.request,
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(text.request) >
    baseline_request,
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(nodes.request) >
    baseline_request,
  )
  assert_eq(
    local_file_store_capacity_bytes(text.capture_fixed),
    local_file_store_capacity_bytes(baseline.capture_fixed),
  )
  assert_eq(
    local_file_store_capacity_bytes(text.capture_row),
    local_file_store_capacity_bytes(baseline.capture_row),
  )
  assert_eq(
    local_file_store_capacity_bytes(nodes.capture_fixed),
    local_file_store_capacity_bytes(baseline.capture_fixed),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(nodes.capture_row) >
    @execution.execution_capacity_retained_bytes(baseline.capture_row),
  )
}

///|
test "Local STORE refuses missing geometry before selecting its recipe" {
  assert_true(local_file_store_recipe_fixture(body=0) is Err(Unsupported))
  assert_true(
    local_file_store_recipe_fixture(body_geometry=(0, 16)) is Err(Unsupported),
  )
  assert_true(
    local_file_store_recipe_fixture(body_geometry=(10000, 0))
    is Err(Unsupported),
  )
  assert_true(local_file_store_recipe_fixture(request=0) is Err(Unsupported))
  assert_true(local_file_store_recipe_fixture(recovery=0) is Err(Unsupported))
  for geometry in [(0, 1365, 16), (4096, 0, 16), (4096, 1365, 0)] {
    assert_true(
      local_file_store_recipe_fixture(preview_geometry=geometry)
      is Err(Unsupported),
    )
  }
}

///|
test "Local STORE capture keeps both fixed envelopes and counts only actual member rows" {
  let recipe = local_file_store_recipe_fixture(
    body=2048,
    body_geometry=(256, 16),
    preview_geometry=(4096, 1365, 16),
    recovery=4096,
  ).unwrap()
  let row = installed_standard_host_capture_row_capacity(2048, 256, 16).unwrap()
  assert_eq(
    local_file_store_capacity_bytes(recipe.capture_row),
    local_file_store_capacity_bytes(row),
  )
  let tree = local_file_store_json_capacity(4096, 1365, 16).unwrap()
  let fixed_retained = 2L * @execution.execution_capacity_retained_bytes(tree)
  let fixed_execution = fixed_retained +
    @execution.execution_capacity_execution_bytes(tree) -
    @execution.execution_capacity_retained_bytes(tree)
  assert_eq(
    @execution.execution_capacity_retained_bytes(recipe.capture_fixed),
    fixed_retained,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(recipe.capture_fixed),
    fixed_execution,
  )
  let captured = prepare_installed_effect_host_input_capture_recipe_extent(
    "files.write",
    [
      recipe.capture_fixed,
      recipe.capture_row,
      recipe.request,
      recipe.physical,
      recipe.application_controls,
      recipe.effect_id,
    ],
    4096,
    1365,
    16,
  ).unwrap()
  let empty = resolve_installed_effect_capture_extent(captured, 0).unwrap()
  assert_eq(
    local_file_store_capacity_bytes(empty.capacity),
    local_file_store_capacity_bytes(recipe.capture_fixed),
  )
  let larger = local_file_store_recipe_fixture(
    body=2048,
    body_geometry=(256, 16),
    preview_geometry=(4096, 1365, 16),
    recovery=4097,
  ).unwrap()
  assert_eq(
    local_file_store_capacity_bytes(larger.capture_row),
    local_file_store_capacity_bytes(recipe.capture_row),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(larger.capture_fixed) >
    fixed_retained,
  )
  let resolved = resolve_installed_effect_capture_extent(captured, 101).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(resolved.capacity)
  let execution = @execution.execution_capacity_execution_bytes(
    resolved.capacity,
  )
  assert_eq(
    retained,
    fixed_retained + 101L * @execution.execution_capacity_retained_bytes(row),
  )
  assert_eq(
    execution,
    fixed_execution + 101L * @execution.execution_capacity_execution_bytes(row),
  )
  let ledger = @resources.create_ledger({
    planning_work: 1,
    attempts: 0,
    holdings: 1,
    transfer_bytes: 0L,
    retained_bytes: retained,
    execution_bytes: execution,
  }).unwrap()
  let pressure = @resources.reserve_capacity(ledger, 1L, 1L).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_capacity(ledger, retained, execution)
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @resources.settle_capacity(ledger, pressure).unwrap()
  let owned = @resources.reserve_capacity(ledger, retained, execution).unwrap()
  @resources.settle_capacity(ledger, owned).unwrap()
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "signed STORE review prices retained row controls and one approved receipt window" {
  let broad = local_file_store_recipe_fixture(control_wire=Some(1510)).unwrap()
  let closed = local_file_store_recipe_fixture(
    control_wire=Some(1510),
    control_response=Some(65536),
  ).unwrap()
  let footprint = local_file_store_footprint_target_capacity().unwrap()
  let grant = local_file_store_grant_capacity().unwrap()
  let row = @execution.execution_capacity_retained_bytes(footprint) +
    @execution.execution_capacity_retained_bytes(grant)
  assert_eq(
    @execution.execution_capacity_retained_bytes(closed.review_row_controls),
    row,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(closed.review_row_controls),
    row,
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(broad.review_row_controls),
    row,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(broad.review_row_controls),
    row,
  )
  let application_retained = @execution.execution_capacity_retained_bytes(
    closed.application_controls,
  )
  let application_peak = @execution.execution_capacity_execution_bytes(
    closed.application_controls,
  )
  let ledger = standard_create_saved_control_capacity(1510, 512, 16).unwrap()
  let projection = local_file_store_json_capacity(65536, 512, 16).unwrap()
  let ledger_retained = @execution.execution_capacity_retained_bytes(ledger)
  let projection_retained = @execution.execution_capacity_retained_bytes(
    projection,
  )
  assert_eq(
    application_retained,
    row + ledger_retained + 3L * 65536L + projection_retained,
  )
  assert_eq(
    application_peak,
    application_retained +
    Int64::max(
      @execution.execution_capacity_execution_bytes(ledger) - ledger_retained,
      @execution.execution_capacity_execution_bytes(projection) -
      projection_retained,
    ),
  )
  assert_eq(
    @execution.execution_capacity_retained_bytes(broad.application_controls) -
    application_retained,
    3L * (1000000L - 65536L),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(broad.application_controls) -
    application_peak,
    3L * (1000000L - 65536L),
  )
}
