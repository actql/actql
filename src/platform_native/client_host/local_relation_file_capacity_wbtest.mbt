///|
fn relation_work_capacity_inputs() -> (
  @row_file.NativeRelationFileSelection,
  @row_file.NativeRelationFileLimits,
) {
  (
    {
      directory: "/fixture",
      name: "records.json",
      resource: "records",
      items_path: ["items"],
      key_path: None,
      primary_identity: "id",
    },
    {
      page: { max_bytes: 8192, max_nodes: 512, max_depth: 8, max_rows: 2, },
      max_work: 1000000,
      chunk_bytes: 7,
      diagnostic_ceiling: 128,
    },
  )
}

///|
test "File entry raw quote preserves count bounds on both targets" {
  assert_true(native_relation_file_entries_read_raw_bytes(0) is None)
  assert_true(native_relation_file_entries_read_raw_bytes(-1) is None)
  let fixed = native_relation_file_entries_read_raw_bytes(1).unwrap()
  let large = native_relation_file_entries_read_raw_bytes(100000).unwrap()
  assert_file_snapshot_raw_placement(fixed, large)
  assert_eq(native_relation_file_entry_raw_quote_control_bytes(), 176L)
}

///|
#cfg(target="native")
fn assert_file_snapshot_raw_placement(
  fixed : Int64,
  large : Int64,
) -> Unit raise {
  let (header, width, terminator, array_header, pointer) = @resources.managed_allocator_geometry().unwrap()
  assert_true(header > 0L && array_header > 0L && pointer > 0L)
  assert_eq(width, 2L)
  assert_eq(terminator, width)
  // Both implemented path bounds are16. The diagnostic has at most237
  // UTF16 units; its pinned builder doubles to256 plus the terminator.
  assert_true(fixed >= array_header + (12L + 3L * 16L) * pointer)
  assert_true(fixed >= header + 257L * width)
  // A large snapshot vector dominates fixed records. No vector or Source is
  // allocated by this arithmetic-only case and no Read capacity is granted.
  assert_eq(large, array_header + (12L + 3L * 100000L) * pointer)
}

///|
#cfg(target="js")
fn assert_file_snapshot_raw_placement(
  fixed : Int64,
  large : Int64,
) -> Unit raise {
  assert_eq(fixed, 0L)
  assert_eq(large, 0L)
}

///|
test "relation entry Read constructor component is distinct from the reserved business bytes" {
  let (selection, _) = relation_work_capacity_inputs()
  let read = native_relation_file_entry_read_control_capacity(selection).unwrap()
  // Independently authored H83/R86/S169 central-tariff vector. This is
  // constructor arithmetic, not a physical-entry or normal-profile proof.
  // The private dedicated capacity variant adds H1/R1 (24 bytes). The
  // clearable Prepared/compiler/definition tuple adds H2/R2/S1 (56 bytes).
  assert_eq(@execution.execution_capacity_retained_bytes(read), 29426L)
  assert_eq(@execution.execution_capacity_execution_bytes(read), 29426L)
  let pending_prepare = 61L * 16L + 73L * 8L + 110L * 8L
  let never_entered_cancel = 22L * 16L + 13L * 8L + 59L * 8L
  assert_eq(pending_prepare, 2440L)
  assert_eq(never_entered_cancel, 928L)
  assert_eq(
    @execution.execution_capacity_retained_bytes(read),
    pending_prepare +
    never_entered_cancel +
    288L +
    23832L +
    192L +
    552L +
    914L +
    280L,
  )
}

///|
test "Whole file UTC constructor covers both original samples without allocator reuse" {
  let quoted = native_relation_whole_file_clock_capacity().unwrap()
  // Independent two-sample vector, including byte/UTF16 payloads and carriers.
  let one = 56L * 16L + 53L * 8L + 81L * 8L + 24L * 2L + 49L
  let carriers = 5L * 16L + 6L * 8L + 2L * 8L
  assert_eq(one, 2065L)
  assert_eq(carriers, 144L)
  assert_eq(
    @execution.execution_capacity_retained_bytes(quoted),
    2L * one + carriers,
  )
  assert_eq(@execution.execution_capacity_execution_bytes(quoted), 4274L)
}

///|
test "Whole Read quotes its refusal diagnostic and preback controls" {
  let (selection, _) = relation_work_capacity_inputs()
  let original = native_relation_file_entry_read_control_capacity(selection).unwrap()
  let diagnostic = native_relation_file_entry_read_control_capacity(
    selection,
    prepared_diagnostic=true,
  ).unwrap()
  // Three simultaneously live H1/R1/S1 envelopes at existing H16/R8/S8.
  assert_eq(
    @execution.execution_capacity_retained_bytes(diagnostic),
    @execution.execution_capacity_retained_bytes(original) + 96L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(diagnostic),
    @execution.execution_capacity_execution_bytes(original) + 96L,
  )
  // New-only caller frontier, independent of the original three failure
  // envelopes above. Business backing itself stays on its original owner.
  let preback = native_relation_whole_file_preback_read_capacity().unwrap()
  assert_eq(8L * 16L + 11L * 8L + 10L * 8L, 296L)
  assert_eq(@execution.execution_capacity_retained_bytes(preback), 296L)
  assert_eq(@execution.execution_capacity_execution_bytes(preback), 296L)
}

///|
#cfg(target="native")
test "Whole prepared refusal diagnostic stays in the SAME Read constructor quote" {
  // Exercise the composed Whole quote with the actual Native File provider
  // and checked graph DATA. Neither constructor performs Source IO or admits
  // physical backing, an Account, a Run or execution permission.
  let (selection, limits) = relation_work_capacity_inputs()
  let diagnostic = native_relation_file_entry_read_control_capacity(
    selection,
    prepared_diagnostic=true,
  ).unwrap()
  let declaration = @rows.generate_row_declaration(
    "native-file-fixture",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [{ name: "id", value_type: "string", nullable: false, }],
      },
    ],
    {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 20,
      max_views: 1,
      max_fields: 1,
    },
  ).unwrap()
  let provider = @row_file.prepare_native_relation_file_provider(
    declaration, selection, limits,
  ).unwrap()
  guard prepare_native_client_program(
      Unsubmitted,
      preparation_values_document(),
      Json,
      preparation_environment(),
      None,
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    )
    is Ok(Computation(prepared)) else {
    fail("Whole quote: original finite graph unavailable")
  }
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  let work = native_relation_whole_file_work_control_capacity(
    selection, limits, provider, graph,
  ).unwrap()
  let whole_read = native_relation_whole_file_entry_read_capacity(
    selection, limits, provider, graph,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(whole_read),
    @execution.execution_capacity_retained_bytes(diagnostic) +
    @execution.execution_capacity_retained_bytes(work) +
    296L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(whole_read),
    @execution.execution_capacity_execution_bytes(diagnostic) +
    @execution.execution_capacity_execution_bytes(work) +
    296L,
  )
}
