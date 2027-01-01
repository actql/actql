///|
fn acquired_serialization_prepared() -> @publication_host.PreparedClientProgram {
  let document =
    #|{"version":"actql/0.1","id":"acquired-serialize","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"select":["id"],"as":"captured"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"serialize":{"format":"jsonl","fields":["id"],"order_by":[{"id":"asc"}],"name":"out.jsonl"},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    analytic_shared_seed_environment(),
    None,
    analytic_shared_seed_limits(),
  ).unwrap()
}

///|
fn acquired_serialization_contracts() -> (
  @client_local_host.ClientInstalledSequenceContracts,
  String,
  String?,
  String?,
) raise {
  (
    registered_installed_sequence_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    Some(@identity.stringify_value(registered_fragment(), 100000, 10000, 100)),
    Some(@identity.stringify_value(registered_ordered(), 100000, 10000, 100)),
  )
}

///|
fn acquired_serialization_capture(
  prepared : @publication_host.PreparedClientProgram,
) -> (@query.CapturedInputSource, @local_connector.ManagedProviderExecution) raise {
  let (registry, values, fragment, ordered) = acquired_serialization_contracts()
  let requirement = @client_local_host.prepare_local_query_requirement(
    prepared, 0, 0, registry, values, fragment, ordered,
  ).unwrap()
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  // Physical rows deliberately disagree with the required Content ordering.
  let receipt = @query.admit_query_receipt(
    sequence,
    ["{\"id\":3}", "{\"id\":1}", "{\"id\":2}"].map(input_cursor),
    3,
    run_limits().input_values,
  ).unwrap()
  let residual = @local_connector.prepare_client_query_residual(
    workspace=residual_test_workspace(),
    sequence,
    receipt,
    fn() { true },
    compute_test_limits(),
    { max_work: 100000, max_bytes: 100000, max_nodes: 10000, max_depth: 100, },
    100,
    10000,
    max_name_bytes=10000,
  ).unwrap()
  let active = @local_connector.client_query_residual_execution(residual)
  let mut complete = false
  for _ in 0..<10000 {
    match @local_connector.advance_managed_provider(active, 1).unwrap() {
      Complete(_, ..) => {
        complete = true
        break
      }
      Continue(..) => ()
      _ => fail("original bounded acquisition did not complete")
    }
  }
  assert_true(complete)
  // Fixture-only trusted wiring verifies the actual guarded completion every
  // time. A parsed row array, successful Bool or copied CID cannot issue it.
  let port = @query.prepare_trusted_capture_port(
    sequence,
    @planning.query_requirement_program(requirement),
    fn(_ : Unit) {
      @local_connector.client_query_residual_output(
        residual, sequence, receipt, 100, 10000,
      ).map(output => (output, 28))
    },
  ).unwrap()
  (@query.capture_verified_source(port, ()).unwrap(), active)
}

///|
fn acquired_serialization_ledger(
  capacity : @execution.ExecutionCapacity,
  short~ : Bool = false,
) -> @resources.Ledger {
  @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: @execution.execution_capacity_retained_bytes(capacity),
    execution_bytes: @execution.execution_capacity_execution_bytes(capacity) -
    (if short { 1L } else { 0L }),
  }).unwrap()
}

///|
fn acquired_serialization_receiver(
  prepared : @publication_host.PreparedClientProgram,
) -> (Int32, Int32) raise {
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("expected one checked Content occurrence")
  }
  assert_eq(step, 3)
  (task, step)
}

///|
fn acquired_serialization_generation_fixture(
  revoke_issuer~ : Bool = false,
) -> Unit raise {
  let prepared = acquired_serialization_prepared()
  let (task, step) = acquired_serialization_receiver(prepared)
  let graph = @publication_host.prepared_client_graph(prepared)
  let unit = @strategy.graph_task_unit_index(graph, task).unwrap()
  let query = @publication_host.prepare_client_query_acquisition(
    prepared, unit, 0,
  ).unwrap()
  assert_eq(@acquisition.query_acquisition_capture(query), @pipeline.Step(1))
  let (registry, values, fragment, ordered) = acquired_serialization_contracts()
  let limits = compute_test_limits()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  // The old empty-input route remains unavailable for an acquired Program.
  assert_true(
    @client_local_host.prepare_client_serialization_prefix(
      prepared, task, step, registry, values, fragment, ordered,
    )
    is None,
  )
  let sequence = @client_local_host.prepare_client_acquired_serialization_prefix(
    prepared, task, step, registry, values, fragment, ordered,
  ).unwrap()
  assert_eq(@execution.generated_sequence_step_index_at(sequence, 0), Some(2))
  assert_eq(@execution.generated_sequence_step_index_at(sequence, 1), Some(3))
  let capacity = @client_local_host.client_acquired_serialization_prefix_capacity(
    prepared, task, step, registry, values, fragment, ordered, limits, measurement,
  ).unwrap()
  let ledger = acquired_serialization_ledger(capacity)
  let (source, acquisition) = acquired_serialization_capture(prepared)
  let prefix = @client_local_host.start_client_acquired_serialization_prefix(
    prepared, task, step, source, registry, values, fragment, ordered, limits, measurement,
    ledger,
  ).unwrap()
  let mut completion : @execution.CompletedOutput? = None
  for _ in 0..<10000 {
    match
      @client_local_host.advance_client_serialization_prefix(prefix, 1).unwrap() {
      Complete(result, ..) => {
        completion = Some(result)
        break
      }
      Continue(..) => ()
      _ => fail("acquired serialization prefix did not complete")
    }
  }
  let output = completion.unwrap()
  assert_eq(@execution.completed_row_count(output), 3)
  for row, expected in [1.0, 2.0, 3.0] {
    guard @execution.completed_cell(output, row, 0) is Some(Number(actual)) else {
      fail("missing numeric id")
    }
    assert_eq(actual, expected)
  }
  let barrier = @publication_host.prepare_client_serialization(
    prepared,
    task,
    step,
    max_work=10000,
  ).unwrap()
  let encoder = @publication_host.start_client_serialization_encoder(
    barrier,
    max_rows=3,
    max_bytes=27,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=100,
  ).unwrap()
  let input = @publication_host.bind_client_serialization_input_read(
    barrier,
    @execution.prepare_serialization_input_read(barrier, output).unwrap(),
    encoder,
    None,
  ).unwrap()
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    3,
    27,
    10000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let construction = @publication_host.measure_prepared_client_serialization_compilation_construction(
    prepared,
    component,
    manifests,
    {
      max_facts: 1000,
      max_witnesses: 1000,
      max_wire_bytes: 1000000,
      max_executable_plan_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
    },
  ).unwrap()
  let compilation = @publication_host.issue_measured_client_serialization_compilation(
    prepared,
    component,
    manifests,
    construction,
    nodes_out=Ref(0L),
  ).unwrap()
  let run = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    run, "local", "acquired-content", "2026-10-10T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 100,
    max_order_work: 1000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 100,
  }
  let schema_limits : @execution.RelationSchemaIdentityLimits = {
    max_fields: 100,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 100,
  }
  let value_limits : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 10000,
  }
  let identity = @query.identify_captured_source_relation(
    source, 3, value_limits, wire, wire, schema_limits, 1000,
  ).unwrap()
  let requirement = @client_local_host.prepare_local_query_requirement(
    prepared, 0, 0, registry, values, fragment, ordered,
  ).unwrap()
  let logical = @publication_host.issue_captured_source_input_logical(
    graph, source, identity, requirement,
  ).unwrap()
  let facts = @planning.query_source_evidence_fact_values(
    @planning.query_requirement_source_evidence_facts(requirement).unwrap(),
  )
  let authority = "sha256:" + "2".repeat(64)
  let fields : @publication.CompletedSourceObservationBody = {
    input: logical,
    source_ref: facts[0],
    source_contract_cid: facts[1],
    schema_evidence_cid: facts[2],
    capability_evidence_cid: "sha256:" + "7".repeat(64),
    authority_scope_cid: authority,
    source_data_policy_cid: facts[3],
    data_classification: facts[4],
    source_view_contract_cid: facts[5],
    observed_at: "2026-10-10T00:00:01.000Z",
    snapshot_ref: "fixture-observation",
  }
  let source_evidence = @publication.seal_completed_source_observation(fields).unwrap()
  let captured = @publication_host.admit_client_serialization_captured_input(
    prepared, component, source, identity, requirement, logical, source_evidence,
    authority, "2026-10-10T00:00:00.000Z", "2026-10-10T00:00:01.000Z",
  ).unwrap()
  let wrong_policy = @publication.seal_completed_source_observation({
    ..fields,
    source_data_policy_cid: "sha256:" + "8".repeat(64),
  }).unwrap()
  assert_true(
    @publication_host.admit_client_serialization_captured_input(
      prepared, component, source, identity, requirement, logical, wrong_policy,
      authority, "2026-10-10T00:00:00.000Z", "2026-10-10T00:00:01.000Z",
    )
    is Err(_),
  )
  assert_true(
    @publication_host.admit_client_serialization_captured_input(
      prepared, component, source, identity, requirement, logical, source_evidence,
      authority, "2026-10-10T00:00:02.000Z", "2026-10-10T00:00:01.000Z",
    )
    is Err(_),
  )
  let scan = @publication_host.start_client_serialization_input_identity(
    input, value_limits, wire, wire, schema_limits, 10000, 10000,
  ).unwrap()
  let mut identified = false
  for _ in 0..<10000 {
    if @execution.advance_completed_relation_identity_scan(scan, 1).unwrap().0 {
      identified = true
      break
    }
  }
  assert_true(identified)
  let receipt = @execution.finish_completed_relation_identity_scan(scan).unwrap()
  assert_true(
    @publication_host.bind_client_serialization_input_identity(
      run, input, receipt, 16384, 256, 16,
    )
    is Err(@publication.RunEvidenceReferenceMismatch("content_input_artifact")),
  )
  let input_evidence = @publication_host.bind_client_acquired_serialization_input_identity(
    run, input, receipt, captured, 16384, 256, 16,
  ).unwrap()
  @execution.cancel_completed_relation_export_receipt(receipt)
  let bytes = StringBuilder()
  let mut header_ready = false
  for _ in 0..<10000 {
    match @publication.advance_content_bytes(encoder, 1) {
      ContentBytesContinue(piece, ..) => bytes.write_string(piece)
      ContentBytesReady(piece, ..) => {
        bytes.write_string(piece)
        header_ready = true
        break
      }
      ContentBytesFailed(_, ..) => fail("content header failed")
    }
  }
  assert_true(header_ready)
  assert_eq(bytes.to_string(), "")
  for row in 0..<3 {
    @publication_host.start_client_serialization_input_row(input, row).unwrap()
    let mut ready = false
    for _ in 0..<10000 {
      match @publication.advance_content_bytes(encoder, 1) {
        ContentBytesContinue(piece, ..) => bytes.write_string(piece)
        ContentBytesReady(piece, ..) => {
          bytes.write_string(piece)
          ready = true
          break
        }
        ContentBytesFailed(_, ..) =>
          fail("captured rows failed byte generation")
      }
    }
    assert_true(ready)
  }
  assert_eq(bytes.to_string(), "{\"id\":1}\n{\"id\":2}\n{\"id\":3}\n")
  let content = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq((content.row_count, content.size_bytes), (3, 27))
  assert_eq(
    content.content_cid,
    "sha256:c83135caa2c4f32882c30d1a3c7d26a0a582da313e810a8978bcc5f5b78d1c49",
  )
  let policy = @publication_host.client_compiled_run_serialization_policy_body(
    run,
  ).unwrap()
  let reference_limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "fixture",
    content_store_cid: "sha256:" + "1".repeat(64),
    workspace_scope_cid: authority,
    storage_scope: "workspace",
    retention_class: "fixture",
    expires_at: None,
    availability_evidence_cid: "sha256:" + "3".repeat(64),
    effective_data_policy_cid: @publication.captured_effect_dependency_body_cid(
      policy,
    ),
    data_classification: "unknown",
    issuer_contract_cid: "sha256:" + "5".repeat(64),
    capture_authority_cid: authority,
  }
  let candidate = @publication.prepare_generated_content_reference(
    encoder, binding, reference_limits,
  ).unwrap()
  // Only this trusted byte fixture issues the reference after exact bytes above.
  if revoke_issuer {
    let before = @resources.ledger_usage(ledger)
    let current = Ref(true)
    let revoked_issuer = @admitted.bind_reference_issuer(
      (_, envelope) => {
        envelope == @publication.generated_content_reference_wire(candidate)
      },
      _ => {
        let admitted = current.val
        current.val = false
        admitted
      },
    )
    let revoked_reference = @publication.issue_generated_content_reference(
      candidate, revoked_issuer, reference_limits,
    ).unwrap()
    assert_false(current.val)
    assert_true(
      @publication_host.complete_client_serialization_generation(
        run,
        definition,
        input,
        input_evidence,
        candidate,
        revoked_reference,
        () => current.val,
        value_limits,
        1000,
      )
      is Err(
        Evidence(
          @publication.RunEvidenceReferenceMismatch(
            "content_generation.reference",
          ),
        ),
      ),
    )
    assert_eq(
      @resources.ledger_usage(ledger).reserved_execution_bytes,
      before.reserved_execution_bytes,
    )
    assert_eq(
      @resources.ledger_usage(ledger).reserved_retention_bytes,
      before.reserved_retention_bytes,
    )
    assert_eq(@query.captured_source_row_count(source), Some(3))
  }
  let live = Ref(true)
  let issuer = @admitted.bind_reference_issuer(
    (_, envelope) => {
      live.val &&
      envelope == @publication.generated_content_reference_wire(candidate)
    },
    _ => live.val,
  )
  let reference = @publication.issue_generated_content_reference(
    candidate, issuer, reference_limits,
  ).unwrap()
  let generation = @publication_host.complete_client_serialization_generation(
    run,
    definition,
    input,
    input_evidence,
    candidate,
    reference,
    () => live.val,
    value_limits,
    1000,
  ).unwrap()
  let originals = @publication_host.client_serialization_generation_source_observations_for(
    generation, run,
  ).unwrap()
  assert_eq(originals.length(), 1)
  assert_eq(originals[0].0, "remote")
  let (original_source, original_input, original_started, original_completed) = @publication.model_source_observation_originals(
    originals[0].1,
  )
  assert_eq(
    @publication.run_evidence_value_identity(original_source),
    @publication.run_evidence_value_identity(source_evidence),
  )
  assert_eq(
    @publication.run_evidence_value_identity(original_input),
    @publication.run_evidence_value_identity(logical),
  )
  assert_eq(
    (original_started, original_completed),
    ("2026-10-10T00:00:00.000Z", "2026-10-10T00:00:01.000Z"),
  )
  // Equal compilation bytes cannot substitute another admitted Run.
  let other_run = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(
    @publication_host.client_serialization_generation_source_observations_for(
      generation, other_run,
    )
    is None,
  )
  let (observation, _) = @publication_host.issue_client_serialization_invocation(
    run, definition, generation, 100000, 10000, 100,
  ).unwrap()
  let observed = @identity.from_json(
    @json.parse(@publication.run_evidence_value_json(observation)),
    10000,
    100,
    100000,
  )
  assert_eq(
    @identity.stringify_value(
      @identity.object_field(observed, "source_evidence_cids").unwrap(),
      1000,
      100,
      10,
    ),
    "[\"" + @publication.run_evidence_value_identity(source_evidence) + "\"]",
  )
  assert_eq(
    @identity.stringify_value(
      @identity.object_field(observed, "capture_started_at").unwrap(),
      1000,
      100,
      10,
    ),
    "\"2026-10-10T00:00:00.000Z\"",
  )
  assert_eq(
    @identity.stringify_value(
      @identity.object_field(observed, "consistency").unwrap(),
      1000,
      100,
      10,
    ),
    "\"independent_snapshots\"",
  )
  assert_true(
    @client_local_host.client_serialization_prefix_work(prefix).unwrap() > 0L,
  )
  assert_true(@resources.ledger_usage(ledger).reserved_execution_bytes > 0L)
  assert_true(
    @client_local_host.cleanup_client_serialization_prefix(prefix) is Ok(true),
  )
  assert_true(
    @client_local_host.cleanup_client_serialization_prefix(prefix) is Ok(true),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_true(@query.captured_source_available(source))
  assert_eq(@query.captured_source_row_count(source), Some(3))
  assert_true(@local_connector.cleanup_managed_provider(acquisition).unwrap())
  assert_false(@query.captured_source_available(source))
  assert_true(
    @publication_host.client_serialization_generation_source_observations_for(
      generation, run,
    )
    is Some(remaining) &&
    remaining.length() == 1,
  )
  live.val = false
  assert_true(
    @publication_host.client_serialization_generation_source_observations_for(
      generation, run,
    )
    is None,
  )
}

///|
test "acquired serialization sorts the original captured rows and preserves borrowed custody after cleanup" {
  acquired_serialization_generation_fixture()
}

///|
test "acquired serialization cancellation retains its reservation until stop and leaves capture owned by its producer" {
  let prepared = acquired_serialization_prepared()
  let (task, step) = acquired_serialization_receiver(prepared)
  let (registry, values, fragment, ordered) = acquired_serialization_contracts()
  let limits = compute_test_limits()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let capacity = @client_local_host.client_acquired_serialization_prefix_capacity(
    prepared, task, step, registry, values, fragment, ordered, limits, measurement,
  ).unwrap()
  let ledger = acquired_serialization_ledger(capacity)
  let (source, acquisition) = acquired_serialization_capture(prepared)
  let prefix = @client_local_host.start_client_acquired_serialization_prefix(
    prepared, task, step, source, registry, values, fragment, ordered, limits, measurement,
    ledger,
  ).unwrap()
  assert_true(
    @client_local_host.advance_client_serialization_prefix(prefix, 1)
    is Ok(Continue(..)),
  )
  assert_true(
    @client_local_host.client_serialization_prefix_work(prefix).unwrap() > 0L,
  )
  assert_true(@client_local_host.cancel_client_serialization_prefix(prefix))
  assert_true(@resources.ledger_usage(ledger).reserved_execution_bytes > 0L)
  let mut stopped = false
  for _ in 0..<10000 {
    match
      @client_local_host.advance_client_serialization_prefix(prefix, 1).unwrap() {
      Stopped(..) => {
        stopped = true
        break
      }
      Continue(..) => ()
      _ => fail("cancelled prefix must not publish completed rows")
    }
  }
  assert_true(stopped)
  assert_true(
    @client_local_host.cleanup_client_serialization_prefix(prefix) is Ok(true),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_true(@query.captured_source_available(source))
  assert_eq(@query.captured_source_row_count(source), Some(3))
  assert_true(@local_connector.cleanup_managed_provider(acquisition).unwrap())
  assert_false(@query.captured_source_available(source))
}

///|
test "acquired serialization rejects a foreign capture and one-short reservation without borrowing or replay" {
  let prepared = acquired_serialization_prepared()
  let (task, step) = acquired_serialization_receiver(prepared)
  let (registry, values, fragment, ordered) = acquired_serialization_contracts()
  let limits = compute_test_limits()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let capacity = @client_local_host.client_acquired_serialization_prefix_capacity(
    prepared, task, step, registry, values, fragment, ordered, limits, measurement,
  ).unwrap()
  let (foreign, foreign_acquisition) = acquired_serialization_capture(
    acquired_serialization_prepared(),
  )
  let ledger = acquired_serialization_ledger(capacity)
  assert_true(
    @client_local_host.start_client_acquired_serialization_prefix(
      prepared, task, step, foreign, registry, values, fragment, ordered, limits,
      measurement, ledger,
    )
    is Err(Capture(_)),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_true(@query.captured_source_available(foreign))
  let (source, acquisition) = acquired_serialization_capture(prepared)
  let short = acquired_serialization_ledger(capacity, short=true)
  assert_true(
    @client_local_host.start_client_acquired_serialization_prefix(
      prepared, task, step, source, registry, values, fragment, ordered, limits,
      measurement, short,
    )
    is Err(Physical(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(short).attempts, 0)
  assert_eq(@resources.ledger_usage(short).reserved_retention_bytes, 0L)
  assert_true(@query.captured_source_available(source))
  assert_true(@local_connector.cleanup_managed_provider(acquisition).unwrap())
  assert_true(
    @local_connector.cleanup_managed_provider(foreign_acquisition).unwrap(),
  )
}
