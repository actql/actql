///|
fn[T] source_restart_ok(
  result : Result[T, @client_local_host.ClientSourceCaptureIssue],
) -> T raise {
  match result {
    Ok(value) => value
    Err(issue) =>
      fail(
        match issue {
          BindingMismatch => "source binding mismatch"
          InvalidDescriptor => "invalid source descriptor"
          CustodyUnavailable => "source custody unavailable"
          Content(IdentityMismatch) => "source content identity mismatch"
          Content(ForeignContract) => "source content foreign contract"
          Content(MetadataLimit) => "source content metadata limit"
          Content(_) => "source content admission failure"
          Capture(_) => "source capture port failure"
          Original(_) => "source original capture failure"
          Readmission(_) => "source retained readmission failure"
          Import(_) => "source representation import failure"
          Export(_) => "source export failure"
          Evidence(_) => "source completion evidence failure"
          Physical(_) => "source physical reservation failure"
          RecoveryRequestFunding(_) =>
            "source recovery request reservation failure"
          RecoveryWorkFunding(_) => "source recovery work reservation failure"
        },
      )
  }
}

///|
fn source_restart_requirement(
  id~ : String = "p",
) -> (@planning.QueryRequirement, @query.QuerySequence) raise {
  let (program, sequence) = query_program_fixture(id~)
  let requirement = @planning.prepare_query_requirement(
    @planning.prepare_query_material(sequence, query_material_limits()).unwrap(),
    program,
    { max_rows: 10, max_value_bytes: 100, },
    query_material_limits(),
  ).unwrap()
  (requirement, sequence)
}

///|
fn source_restart_export(
  route : @mock.QueryRealization,
  binding : String,
  fund~ : ((Int64, Int64) -> Bool)? = None,
) -> (@client_local_host.ClientSourceCaptureExport, @query.CapturedInputSource) raise {
  let (requirement, sequence) = source_restart_requirement()
  let (query_body, evidence_body) = query_evidence_test_bodies()
  let contracts = @planning.admit_query_evidence_contracts(
    query_body,
    evidence_body,
    query_capture_limits(),
  ).unwrap()
  let issuer = @mock.prepare_mock_query_issuer(
    contracts, requirement, "source-restart-test", 100,
  ).unwrap()
  let attempt = query_issuer_attempt(issuer, sequence, route)
  query_issuer_run(attempt)
  let records = @mock.issue_mock_query_records(attempt, query_material_limits()).unwrap()
  let observation = @mock.capture_mock_query(
    issuer,
    attempt,
    records,
    query_capture_limits(),
  ).unwrap()
  let source = @mock.mock_captured_source(issuer, attempt, observation).unwrap()
  let exported = @client_local_host.export_client_source_capture(
    source,
    requirement,
    binding,
    fund~,
  ).unwrap()
  @mock.close_mock_query_issuer(issuer)
  assert_false(@query.captured_source_available(source))
  (exported, source)
}

///|
test "durable source bridge restores exact Native and Broad values under fresh checked owners" {
  let binding = "run-a/task-0/input-0/attempt-1/native-or-broad/table-a/generation-1"
  for route in [@mock.NativeQuery, @mock.BroadWithResidual] {
    let (exported, original) = source_restart_export(route, binding)
    assert_eq(@client_local_host.client_source_capture_export_rows(exported), [
      "{\"id\":3}", "{\"id\":2}",
    ])
    let (requirement, query) = source_restart_requirement()
    assert_false(@query.captured_source_matches_query(original, query))
    let owner = source_restart_ok(
      @client_local_host.restore_client_source_capture(
        requirement,
        @client_local_host.client_source_capture_export_requirement(exported),
        binding,
        @client_local_host.client_source_capture_export_binding(exported),
        @client_local_host.client_source_capture_export_descriptor(exported),
        @client_local_host.client_source_capture_export_rows(exported),
        fn() { true },
      ),
    )
    let restored = @client_local_host.client_source_capture_source(owner).unwrap()
    assert_true(@query.captured_source_matches_query(restored, query))
    let receiver = typed_receiver(
      @query.query_sequence_owner(query),
      "[{\"select\":[\"id\"]}]",
    )
    let bound = @query.bind_captured_source(restored, receiver, 0).unwrap()
    let attempt = @execution.prepare_local_compute_attempt(
      compute_test_sequence(receiver),
      [bound],
      3,
    ).unwrap()
    let completed = @execution.execute_local_compute_attempt(
      attempt,
      compute_test_limits(),
    ).unwrap()
    let output = @execution.completed_output(completed, Step(0)).unwrap()
    assert_eq(@execution.completed_row_count(output), 2)
    assert_true(@execution.completed_cell(output, 0, 0) is Some(Number(3)))
    assert_true(@execution.completed_cell(output, 1, 0) is Some(Number(2)))
    assert_true(@client_local_host.close_client_source_capture(owner))
    assert_false(@client_local_host.close_client_source_capture(owner))
    assert_false(@query.captured_source_available(restored))
  }
}

///|
test "durable Query export funds the measured rows before restoring the same capture" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let measured_workspace = Ref(0L)
  let (exported, _) = source_restart_export(
    @mock.NativeQuery,
    binding,
    fund=Some((retained, working) => {
      if retained == 0L {
        measured_workspace.val = Int64::max(measured_workspace.val, working)
      }
      working >= retained
    }),
  )
  assert_true(measured_workspace.val > 0L)
  let (requirement, _) = source_restart_requirement()
  let restored = source_restart_ok(
    @client_local_host.restore_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      @client_local_host.client_source_capture_export_binding(exported),
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      () => true,
    ),
  )
  let source = @client_local_host.client_source_capture_source(restored).unwrap()
  assert_eq(@query.captured_source_row_count(source), Some(2))
  assert_true(@client_local_host.close_client_source_capture(restored))
}

///|
test "durable source bridge rejects descriptor and rows without verified custody" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let (requirement, _) = source_restart_requirement()
  assert_true(
    @client_local_host.restore_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      fn() { false },
    )
    is Err(CustodyUnavailable),
  )
  assert_true(
    @client_local_host.restore_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      @client_local_host.client_source_capture_export_descriptor(exported),
      ["{\"id\":3}", "{\"id\":9}"],
      fn() { true },
    )
    is Err(Content(_)),
  )
}

///|
test "durable source bridge fences another occurrence physical binding and Program" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let descriptor = @client_local_host.client_source_capture_export_descriptor(
    exported,
  )
  let rows = @client_local_host.client_source_capture_export_rows(exported)
  let requirement_cid = @client_local_host.client_source_capture_export_requirement(
    exported,
  )
  let (requirement, _) = source_restart_requirement()
  for
    changed in [
      "run-b/task-0/input-0/attempt-1/native/table-a/generation-1", "run-a/task-1/input-0/attempt-1/native/table-a/generation-1",
      "run-a/task-0/input-0/attempt-2/native/table-a/generation-1", "run-a/task-0/input-0/attempt-1/broad/table-a/generation-1",
      "run-a/task-0/input-0/attempt-1/native/table-b/generation-1", "run-a/task-0/input-0/attempt-1/native/table-a/generation-2",
    ] {
    assert_true(
      @client_local_host.restore_client_source_capture(
        requirement,
        requirement_cid,
        changed,
        binding,
        descriptor,
        rows,
        fn() { true },
      )
      is Err(BindingMismatch),
    )
  }
  let (foreign, _) = source_restart_requirement(id="another-program")
  assert_true(
    @client_local_host.restore_client_source_capture(
      foreign,
      requirement_cid,
      binding,
      binding,
      descriptor,
      rows,
      fn() { true },
    )
    is Err(BindingMismatch),
  )
}

///|
test "durable source bridge preserves receiving custody revocation after conversion" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let (requirement, _) = source_restart_requirement()
  let held = Ref(true)
  let owner = source_restart_ok(
    @client_local_host.restore_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      fn() { held.val },
    ),
  )
  let source = @client_local_host.client_source_capture_source(owner).unwrap()
  held.val = false
  assert_true(@client_local_host.client_source_capture_source(owner) is None)
  assert_false(@query.captured_source_available(source))
  assert_true(@client_local_host.close_client_source_capture(owner))
}

///|
test "durable source bridge keeps original observation binding and charged DAG cleanup custody" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let (graph, _, requirement) = resident_native_source_setup(
    evidence_members=true,
  )
  let query = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let (query_body, evidence_body) = query_evidence_test_bodies()
  let contracts = @planning.admit_query_evidence_contracts(
    query_body,
    evidence_body,
    query_capture_limits(),
  ).unwrap()
  let issuer = @mock.prepare_mock_query_issuer(
    contracts, requirement, "saved-source", 100,
  ).unwrap()
  let attempt = query_issuer_attempt(issuer, query, @mock.NativeQuery)
  query_issuer_run(attempt)
  let records = @mock.issue_mock_query_records(attempt, query_material_limits()).unwrap()
  let observation = @mock.capture_mock_query(
    issuer,
    attempt,
    records,
    query_capture_limits(),
  ).unwrap()
  let source = @mock.mock_captured_source(issuer, attempt, observation).unwrap()
  let limits = native_publication_export_limits()
  let identity = @query.identify_captured_source_relation(
    source,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  let logical = @publication_host.issue_captured_source_input_logical(
    graph, source, identity, requirement,
  ).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let policy = "sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf"
  let (source_ref, source_contract) = @planning.query_requirement_source(
    requirement,
  )
  // An independent saved observation fixture exercises the same binding
  // reader used by acquired Effect invocation publication. No new issuer is
  // consulted during restoration and its original snapshot reference survives.
  let evidence_json : Json = {
    "version": "actql-source-evidence/0.1",
    "source_ref": source_ref,
    "input_logical_cid": @publication.run_evidence_value_identity(logical),
    "source_contract_cid": source_contract,
    "schema_evidence_cid": "sha256:" + "b".repeat(64),
    "capability_evidence_cid": "sha256:" + "c".repeat(64),
    "authority_scope_cid": scope,
    "source_data_policy_cid": policy,
    "effective_data_policy_cid": policy,
    "data_classification": "unknown",
    "source_view_contract_cid": source_contract,
    "output_carrier": "relation",
    "read_mode": "snapshot",
    "observed_at": "2026-10-03T00:00:01.000Z",
    "snapshot_ref": @mock.mock_query_observation_cid(observation),
    "completeness": "complete",
    "consistency_level": "snapshot",
    "ordering_evidence": { "stable": false, "keys": [] },
  }
  let saved_evidence = @publication.seal_run_evidence_value(
    "source_evidence",
    evidence_json.stringify(),
    32768,
    256,
    16,
  ).unwrap()
  let exported = @client_local_host.export_client_source_capture(
    source, requirement, binding,
  ).unwrap()
  let original_logical_wire = @publication.run_evidence_value_json(logical)
  @mock.close_mock_query_issuer(issuer)
  let (next_graph, _, next_requirement) = resident_native_source_setup(
    evidence_members=true,
  )
  let capacity = pending_capture_capacity(next_requirement)
  let quantities = @acquisition_host.client_duckdb_capture_capacity_values(
    capacity,
  )
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 1000000L,
    retained_bytes: quantities[0],
    execution_bytes: quantities[1],
  }).unwrap()
  let restored = source_restart_ok(
    @client_local_host.restore_accounted_client_source_capture(
      next_requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      ledger,
      source_restart_installed_capacity(capacity),
      fn() { true },
    ),
  )
  let captured = @client_local_host.accounted_client_source_capture_source(
    restored,
  ).unwrap()
  let restored_identity = @query.identify_captured_source_relation(
    captured,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  let restored_logical = @publication_host.issue_captured_source_input_logical(
    next_graph, captured, restored_identity, next_requirement,
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(restored_logical),
    original_logical_wire,
  )
  assert_true(
    @publication.admit_completed_source_observation_binding(
      saved_evidence, restored_logical, source_ref, source_contract, scope, policy,
      32768, 256, 16,
    )
    is Ok(_),
  )
  assert_true(@resources.ledger_usage(ledger).held_bytes > 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  let run = @strategy.open_captured_dag(next_graph, captured, ledger).unwrap()
  assert_true(
    @client_local_host.retain_accounted_client_source_capture_task(
      restored, run, 1,
    )
    is Err(BindingMismatch),
  )
  @client_local_host.retain_accounted_client_source_capture_task(
    restored, run, 0,
  ).unwrap()
  let occurrence = @strategy.graph_result_occurrence(next_graph, 0).unwrap()
  let borrow = @strategy.borrow_captured_any_result_output(
    run, 0, occurrence, 10,
  ).unwrap()
  assert_false(
    @client_local_host.close_accounted_client_source_capture(restored),
  )
  assert_true(
    @client_local_host.accounted_client_source_capture_cleanup_pending(restored),
  )
  assert_true(@resources.ledger_usage(ledger).held_bytes > 0L)
  @strategy.release_captured_any_result_borrow(borrow) |> ignore
  assert_false(
    @client_local_host.accounted_client_source_capture_cleanup_pending(restored),
  )
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_true(
    @client_local_host.close_accounted_client_source_capture(restored),
  )
}

///|
test "accounted source restore keeps configured Model quantities and original failed reservation history" {
  let binding = "run-a/task-0/input-0/attempt-1/native/table-a/generation-1"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let (requirement, _) = source_restart_requirement()
  let capacity = source_restart_installed_capacity(
    pending_capture_capacity(requirement),
  )
  let quantities = @client_local_host.installed_capture_capacity_values(
    capacity,
  )
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 1000000L,
    retained_bytes: quantities[0],
    execution_bytes: quantities[1],
  }).unwrap()
  let model_limits : @resources.QuantityAmounts = {
    tokens: 2L,
    cost_units: 3L,
    duration_ms: 5L,
  }
  @resources.configure_quantities(ledger, model_limits).unwrap()
  // An independent original Model reservation already owns all configured
  // quantities. Restoring Source custody consumes none and cannot reset it.
  let model = @resources.reserve_attempt(
    ledger,
    0L,
    0L,
    0L,
    quantities=Some(model_limits),
  ).unwrap()
  let model_before = @resources.quantity_usage(ledger)
  let limits_before = @resources.ledger_admission_limits(ledger)
  let descriptor = @client_local_host.client_source_capture_export_descriptor(
    exported,
  )
  let restore = fn(wire : String) {
    @client_local_host.restore_accounted_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      wire,
      @client_local_host.client_source_capture_export_rows(exported),
      ledger,
      capacity,
      () => true,
    )
  }
  let restored = source_restart_ok(restore(descriptor))
  assert_true(
    @client_local_host.accounted_client_source_capture_source(restored)
    is Some(_),
  )
  assert_eq(@resources.quantity_usage(ledger), model_before)
  assert_eq(@resources.ledger_admission_limits(ledger), limits_before)
  let actual_held = @resources.ledger_usage(ledger).held_bytes
  assert_true(actual_held > 0L && actual_held < quantities[0])
  // The restored Source consumes one attempt. The original Model still owns
  // its separate reserved attempt and its unchanged quantities.
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 1)
  assert_true(
    @client_local_host.close_accounted_client_source_capture(restored),
  )
  assert_false(
    @client_local_host.accounted_client_source_capture_cleanup_pending(restored),
  )
  let mut after_close = @resources.ledger_usage(ledger)
  assert_eq(after_close.attempts, 1)
  assert_eq(after_close.reserved_attempts, 1)
  assert_eq(after_close.held_bytes, 0L)
  assert_eq(after_close.reserved_execution_bytes, 0L)
  // Failed decoding settles only its own reservation. Keep every actual
  // cumulative counter, including the earlier successful capture's peak.
  assert_true(restore("{}") is Err(InvalidDescriptor))
  assert_eq(@resources.ledger_usage(ledger), after_close)
  assert_eq(@resources.quantity_usage(ledger), model_before)
  // A live original capacity token exhausts each physical byte dimension.
  // Refusal cannot alter the blocker, history, or Model quantities.
  for (retained, execution) in [(quantities[0], 0L), (0L, quantities[1])] {
    let blocker = @resources.reserve_capacity(ledger, retained, execution).unwrap()
    let before = @resources.ledger_usage(ledger)
    if retained > 0L {
      assert_true(restore(descriptor) is Err(Physical(RetentionLimit)))
    } else {
      assert_true(restore(descriptor) is Err(Physical(ExecutionLimit)))
    }
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_eq(@resources.quantity_usage(ledger), model_before)
    @resources.settle_capacity(ledger, blocker).unwrap()
    // This real larger blocker advances the cumulative peak; releasing it
    // cannot rewrite that observation to the earlier smaller capture peak.
    after_close = {
      ..after_close,
      peak_retention_bytes: before.peak_retention_bytes,
    }
    assert_eq(@resources.ledger_usage(ledger), after_close)
  }
  // Source neutrality grants no additional Model capacity on this Ledger.
  assert_true(
    @resources.reserve_attempt(
      ledger,
      0L,
      0L,
      0L,
      quantities=Some({ tokens: 1L, cost_units: 0L, duration_ms: 0L, }),
    )
    is Err(TokenLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), after_close)
  assert_eq(@resources.quantity_usage(ledger), model_before)
  assert_true(
    @resources.quantity_configuration_matches(ledger, Some(model_limits)),
  )
  @resources.settle_reservation(ledger, model).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "small accounted Source restoration funds receiving construction without physical acquisition budget" {
  let binding = "same-run/source-0/original-attempt/current-generation"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let (requirement, query) = source_restart_requirement()
  let capacity = source_restart_installed_capacity(
    pending_capture_capacity(requirement),
  )
  let physical = @client_local_host.installed_capture_capacity_values(capacity)
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 2,
    holdings: 2,
    transfer_bytes: 0L,
    retained_bytes: 4194304L,
    execution_bytes: 8388608L,
  }).unwrap()
  // This is the unchanged original native/broad declaration, not a lower
  // physical-query profile. Only completed-custody reconstruction is selected.
  assert_true(physical[1] > 8388608L)
  let limits = @resources.ledger_admission_limits(ledger)
  let restored = source_restart_ok(
    @client_local_host.restore_accounted_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      @client_local_host.client_source_capture_export_binding(exported),
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      ledger,
      capacity,
      () => true,
    ),
  )
  let source = @client_local_host.accounted_client_source_capture_source(
    restored,
  ).unwrap()
  assert_true(@query.captured_source_matches_query(source, query))
  assert_true(@resources.ledger_usage(ledger).held_bytes > 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  assert_eq(@resources.ledger_admission_limits(ledger), limits)
  assert_true(
    @client_local_host.close_accounted_client_source_capture(restored),
  )
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
test "accounted Source reconstruction refuses overbudget and revoked originals before returning a capture" {
  let binding = "same-run/source-0/original-attempt/current-generation"
  let (exported, _) = source_restart_export(@mock.NativeQuery, binding)
  let (requirement, _) = source_restart_requirement()
  let capacity = source_restart_installed_capacity(
    pending_capture_capacity(requirement),
  )
  let restore = fn(ledger : @resources.Ledger, available : () -> Bool) {
    @client_local_host.restore_accounted_client_source_capture(
      requirement,
      @client_local_host.client_source_capture_export_requirement(exported),
      binding,
      binding,
      @client_local_host.client_source_capture_export_descriptor(exported),
      @client_local_host.client_source_capture_export_rows(exported),
      ledger,
      capacity,
      available,
    )
  }
  let small = @resources.create_ledger({
    planning_work: 0,
    attempts: 2,
    holdings: 2,
    transfer_bytes: 0L,
    retained_bytes: 4194304L,
    execution_bytes: 0L,
  }).unwrap()
  let before = @resources.ledger_usage(small)
  assert_true(restore(small, () => true) is Err(Physical(ExecutionLimit)))
  assert_eq(@resources.ledger_usage(small), before)
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 2,
    holdings: 2,
    transfer_bytes: 0L,
    retained_bytes: 4194304L,
    execution_bytes: 8388608L,
  }).unwrap()
  assert_true(restore(ledger, () => false) is Err(CustodyUnavailable))
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)

  assert_eq(
    @client_local_host.client_source_capture_export_rows(exported).length(),
    2,
  )
  let before_handoff = @resources.ledger_usage(ledger)
  let custody_checks = Ref(0)
  let interrupted = restore(ledger, () => {
    custody_checks.val += 1
    // Admission and the first saved row are current. The second row loses
    // the original custody before the receiving Host can readmit it.
    custody_checks.val <= 2
  })
  assert_true(interrupted is Err(CustodyUnavailable))
  assert_eq(custody_checks.val, 3)
  let after_handoff = @resources.ledger_usage(ledger)
  assert_eq(after_handoff.attempts, before_handoff.attempts + 1)
  assert_eq(after_handoff.transferred_bytes, before_handoff.transferred_bytes)
  assert_eq(after_handoff.held_bytes, 0L)
  assert_eq(after_handoff.live_reservations, 0)
  assert_eq(after_handoff.reserved_retention_bytes, 0L)
  assert_eq(after_handoff.reserved_execution_bytes, 0L)
}

///|
fn source_restart_installed_capacity(
  pending : @acquisition_host.ClientDuckDBCaptureCapacity,
) -> @client_local_host.ClientInstalledCaptureCapacity {
  let (requirement, retained, execution) = @acquisition_host.client_duckdb_capture_capacity_parts(
    pending,
  )
  @client_local_host.installed_pending_query_capture_capacity(
    requirement, retained, execution,
  ).unwrap()
}
