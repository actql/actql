///|
fn issue_scope_model_result_import_observations(
  owner : PreparedClientEffectComputation,
  scope : ClientInferCallScope,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)? = None,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectLocalInvocationIssue,
] {
  let occurrence = scope.plan.occurrence
  if !client_infer_occurrence_matches_effect(occurrence, owner) {
    return Err(IncompleteResultImports)
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  issue_original_scope_result_import_observations(
    program,
    scope,
    EffectScope,
    max_bytes,
    max_nodes,
    max_depth,
    before_body~,
  )
}

///|
// External acquisitions and imported Results are independent inventories.
// Use the checked consumer ports even when the producer acquired no Sources.
fn live_model_scope_imports(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectAcquiredEvidenceIssue,
] {
  if scope.result_inputs.is_empty() {
    return Ok([])
  }
  guard compiled.compilation is Effects(allowed) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  issue_scope_model_result_import_observations(
    allowed.compilation.owner,
    scope,
    max_bytes,
    max_nodes,
    max_depth,
    before_body~,
  ).map_err(issue => ClientEffectAcquiredEvidenceIssue::Invocation(issue))
}

///|
fn combined_unit_finish_export(
  exported : @strategy.CapturedEffectLocalResultExport,
) -> (
  @execution.CompletedOutputExport,
  @execution.CompletedRelationExportReceipt,
) {
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  for _ in 0..<100 {
    if @execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
      break
    }
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  while @execution.next_completed_output_export_canonical_row(
          stream, 1000, 20, 1000,
        ).unwrap()
        is Some(_) {

  }
  (stream, @execution.finish_completed_relation_export(stream).unwrap().0)
}

///|
// Actual checked same-Unit binary JOIN, original captures and completed local
// producer. Synthetic Source observations are not provider/Host acceptance.
fn combined_unit_whole_capture(
  prepared : PreparedClientEffectComputation,
  live : Ref[Bool],
  input_index : Int32,
  stage~ : Int32 = 0,
  availability_checks~ : Ref[Int32]? = None,
  original_catalog~ : Bool = false,
  amount~ : Int32 = 7,
) -> (
  @query.CapturedInputSource,
  @query.CapturedSourceRelationIdentity,
  @acquisition.SourceAcquisition,
  @publication.RunEvidenceValue,
  @publication.RunEvidenceValue,
) {
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  let acquisition = prepare_client_effect_source_acquisition(
    prepared, stage, input_index,
  ).unwrap()
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let coordinate = Array::makei(
      client_direct_acquisition_occurrence_count(direct),
      i => client_direct_acquisition_occurrence_at(direct, i).unwrap(),
    )
    .iter()
    .find_first(value => value.0 == stage && value.1 == input_index)
    .unwrap()
  let owner = @strategy.graph_task_owner(graph, coordinate.2).unwrap()
  let input_slot = match @acquisition.source_acquisition_input(acquisition) {
    @pipeline.Input(slot) => slot
    _ => input_index
  }
  let model = prepared_client_effect_infer_occurrences(prepared).bind(values => {
    values.iter().find_first(value => value.stage == stage)
  })
  let sequence = match model {
    Some(original) =>
      @lower.prepare_sequence_with_infer_boundary(
        owner,
        original.step,
        run_materials_limits().sequence,
      ).unwrap()
    None =>
      @lower.prepare_sequence(owner, run_materials_limits().sequence).unwrap()
  }
  let rows = @execution.capture_input(
    owner,
    input_slot,
    [scalar_profile_cursor("{\"amount\":\{amount},\"id\":1}")],
    max_rows=1,
    string_try_number_execution_limits().rows.input_values,
  ).unwrap()
  let original = @execution.prepare_supplied_relation_read(
    owner,
    input_slot,
    rows,
    () => {
      if availability_checks is Some(count) {
        count.val += 1
      }
      live.val
    },
  ).unwrap()
  let proof = Ref(original)
  let port = @query.prepare_trusted_source_input_capture_port(
    whole_source_capture_contracts(),
    sequence,
    acquisition,
    @checked.source_identity(@strategy.graph_program(graph)),
    2,
    8,
    fn(actual : Ref[@execution.SuppliedRelationRead]) {
      if physical_equal(actual, proof) && live.val {
        Some((actual.val, 41))
      } else {
        None
      }
    },
  ).unwrap()
  let captured = @query.capture_verified_source_input(port, proof).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 2,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let identity = @query.identify_captured_source_relation(
    captured,
    1,
    {
      max_nodes: 10000,
      max_text_bytes: 10000,
      max_depth: 20,
      max_work: 1000000,
    },
    wire,
    wire,
    { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    20000,
  ).unwrap()
  let input = issue_captured_whole_source_input_logical(
    graph,
    captured,
    identity,
    acquisition,
    task=coordinate.2,
  ).unwrap()
  let facts = @planning.source_acquisition_evidence_facts(acquisition).unwrap()
  let authority = "sha256:" + "a".repeat(64)
  let (schema_evidence, capability_evidence) = if original_catalog {
    @environment.connector_source_evidence_member_cids(
      @planning.source_acquisition_evidence_members(acquisition).unwrap(),
    )
  } else {
    (facts.carrier_schema_contract_cid, "sha256:" + "b".repeat(64))
  }
  let observation = @publication.seal_completed_source_observation({
    input,
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    schema_evidence_cid: schema_evidence,
    capability_evidence_cid: capability_evidence,
    authority_scope_cid: authority,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    observed_at: "2026-11-11T00:00:01.000Z",
    snapshot_ref: "fixture-snapshot",
  }).unwrap()
  (captured, identity, acquisition, observation, input)
}

///|
fn combined_unit_output_limits(
  values : @execution.ValueLimits,
  wire : @execution.RowWireLimits,
) -> PublicationOutputExportLimits {
  {
    max_result_fields: 2,
    max_result_mapping_work: 1000,
    max_result_order_work: 10000,
    max_result_workspace_entries: 20,
    max_rows: 10,
    values,
    payload_wire: wire,
    logical_wire: wire,
    schema: { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    max_batch_bytes: 1000,
  }
}

///|
fn combined_unit_model_compilation(
  prepared : PreparedClientEffectComputation,
  consumer_model : Bool,
) -> (ClientEffectAllowedRun, @publication.PublicationContract) raise {
  let bounds = run_materials_limits()
  let infers = if consumer_model {
    prepared_client_effect_infer_occurrences(prepared)
    .unwrap()
    .map(occurrence => {
      match
        issue_installed_client_composed_infer_plan_graph(
          occurrence,
          client_infer_graph_test_execution(
            occurrence.owner,
            occurrence=Some(occurrence),
          ),
          bounds.sequence,
          bounds.max_evidence_bytes,
          bounds.max_evidence_nodes,
          bounds.max_evidence_depth,
        ) {
        Ok(value) => value
        Err(UnsupportedProgram) => fail("later Model graph UnsupportedProgram")
        Err(ForeignExecution) => fail("later Model graph ForeignExecution")
        Err(InvalidDependency) => fail("later Model graph InvalidDependency")
        Err(ItemLimit(_)) => fail("later Model graph ItemLimit")
        Err(Input(_)) => fail("later Model graph Input")
        Err(Mapping(_)) => fail("later Model graph Mapping")
        Err(Result(_)) => fail("later Model graph Result")
        Err(Encoding) => fail("later Model graph Encoding")
        Err(_) => fail("later Model graph other typed issue")
      }
    })
  } else {
    []
  }
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    infer=if infers.length() == 1 { Some(infers[0]) } else { None },
    infers=if infers.length() == 1 { [] } else { infers },
    source_free_policy=None,
  )
  let compilation = match compilation {
    Ok(value) => value
    Err(UnsupportedProgram) =>
      fail("later Model whole compilation UnsupportedProgram")
    Err(ForeignInferOwner) =>
      fail("later Model whole compilation ForeignInferOwner")
    Err(Graph(_)) => fail("later Model whole compilation Graph")
    Err(EffectPlan(_)) => fail("later Model whole compilation EffectPlan")
    Err(_) => fail("later Model whole compilation other typed issue")
  }
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "combined-unit", "original-combined-run", "2026-11-11T00:00:00.000Z",
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  (allowed, definition)
}

///|
fn combined_unit_model_input_receipt(
  output : @execution.CompletedOutput,
  values : @execution.ValueLimits,
) -> @execution.CompletedRelationExportReceipt {
  let model_wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let identity = @execution.start_completed_relation_identity_scan(
    output,
    10,
    values,
    model_wire,
    model_wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    1000000,
    100000,
    incremental_metadata=true,
  ).unwrap()
  for _ in 0..<10000 {
    if @execution.advance_completed_relation_identity_scan(identity, 31).unwrap().0 {
      break
    }
  }
  @execution.finish_completed_relation_identity_scan(identity).unwrap()
}

///|
fn check_combined_unit_receiving_ports(
  dag : @strategy.CapturedDAG,
  task : Int32,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measure : @execution.FixedInputGuardMeasureLimits,
) -> Unit raise {
  let graph = @strategy.captured_dag_graph(dag)
  let owner = @strategy.graph_task_owner(graph, task).unwrap()
  let target = @strategy_view.graph_task_target(graph, task).unwrap()
  let origins = @strategy_view.graph_task_input_origins(graph, task).unwrap()
  assert_eq(origins.length(), 2)
  let edges = [0, 1].map(index => {
    client_graph_unit_result_import_edge(graph, task, index).unwrap()
  })
  assert_true(edges[0] != edges[1])
  let port = @strategy_view.graph_result_input_port(graph, edges[0])
    .unwrap()
    .unwrap()
  assert_true(
    @strategy_view.graph_result_input_port(graph, edges[1]) is Ok(Some(second)) &&
    physical_equal(port, second),
  )
  let positions = edges.map(edge => {
    @strategy.data_edge_input(@strategy.graph_data_at(graph, edge).unwrap())
  })
  let sorted = positions.copy()
  sorted.sort()
  assert_eq(sorted, [0, 1])
  assert_true(
    @strategy.captured_task_input(
      dag,
      task,
      10000,
      20000,
      input_index=positions[0],
      data_index=edges[1],
    )
    is Err(NotReady),
  )
  let reads = Array::makei(2, index => {
    let edge = if positions[0] == index { edges[0] } else { edges[1] }
    @strategy.captured_task_input(
      dag,
      task,
      10000,
      20000,
      input_index=index,
      data_index=edge,
    ).unwrap()
  })
  let source = @execution.producer_read_original_output(reads[0]).unwrap()
  assert_true(
    @execution.completed_output_occurrences_same(
      @execution.producer_read_source_occurrence(reads[0]),
      @execution.producer_read_source_occurrence(reads[1]),
    ),
  )
  assert_false(@execution.producer_read_same_binding(reads[0], reads[1]))
  let provider = @local.local_bounded_relation_provider(
    execution, measure, sequence,
  ).unwrap()
  let running = @local.start_managed_provider_with_inputs_and_execution(
    provider,
    sequence,
    reads.map(@local.managed_provider_relation_input),
    100,
    20000,
    execution,
  ).unwrap()
  defer {
    @local.cancel_managed_provider(running) |> ignore
    assert_true(@local.cleanup_managed_provider(running) is Ok(true))
  }
  let output = for _ in 0..<10000 {
    match @local.advance_managed_provider(running, 31).unwrap() {
      @local.Complete(value, ..) => break value
      @local.Continue(..) | @local.Settling(_, ..) => ()
      _ => fail("two-port Result receiver did not complete")
    }
  } nobreak {
    fail("two-port Result receiver exceeded its work envelope")
  }
  let fixed = reads.map(@execution.fixed_completed_relation_read)
  let seal = inputs => {
    @execution.anchor_completed_output_task_inputs(
      output, owner, target, origins, inputs,
    )
  }
  let anchored = seal(fixed).unwrap()
  assert_true(
    @execution.completed_output_matches_task_inputs(
      anchored, owner, origins, fixed,
    ),
  )
  for foreign in [fixed.rev(), [fixed[0], fixed[0]], [fixed[0]]] {
    assert_true(seal(foreign) is None)
    assert_false(
      @execution.completed_output_matches_task_inputs(
        anchored, owner, origins, foreign,
      ),
    )
  }
  let first_edge = if positions[0] == 0 { edges[0] } else { edges[1] }
  let edge = @strategy.graph_data_at(graph, first_edge).unwrap()
  let original_owner = @strategy.graph_task_owner(
    graph,
    @strategy.data_edge_producer(edge),
  ).unwrap()
  // Imported Results are bound at the declared input. The Task can expose
  // that input as an operation operand without changing the Reader binding.
  let rebuilt = @execution.bind_completed_input(
    owner,
    @execution.producer_read_input_index(reads[0]),
    original_owner,
    source,
  ).unwrap()
  let replacement = @execution.prepare_producer_read(
    owner, rebuilt, 10000, 20000,
  ).unwrap()
  assert_false(@execution.producer_read_same_binding(reads[0], replacement))
  fixed[0] = @execution.fixed_completed_relation_read(replacement)
  assert_false(
    @execution.completed_output_matches_task_inputs(
      anchored, owner, origins, fixed,
    ),
  )
  fixed[0] = @execution.fixed_completed_relation_read(reads[0])
  assert_true(
    @execution.completed_output_matches_task_inputs(
      anchored, owner, origins, fixed,
    ),
  )
}

///|
priv struct CombinedModelPredecessor {
  operations : @local_driver.LocalManagedDispatchOperations[Int32]
  payload_live : Ref[Bool]
}

///|
fn start_combined_unit_predecessor_at_capacity(
  dag : @strategy.CapturedDAG,
  task : Int32,
  dispatch : @local_driver.LocalManagedDispatchConfiguration[Int32],
) -> Result[
  @local_driver.LocalManagedDispatchOperations[Int32],
  @local_driver.LocalDispatchIssue,
] raise {
  let ledger = @strategy.captured_dag_ledger(dag)
  let limits = @resources.ledger_admission_limits(ledger)
  let before = @resources.ledger_usage(ledger)
  let (_, required) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  let headroom = limits.execution_bytes - before.reserved_execution_bytes
  assert_true(required > 0L && required <= headroom)
  let spare = headroom - required
  let short = @resources.reserve_capacity(ledger, 0L, spare + 1L).unwrap()
  let before_refusal = @resources.ledger_usage(ledger)
  let refusal = @local_driver.start_local_managed_dispatch_node(dispatch)
  let after_refusal = @resources.ledger_usage(ledger)
  @resources.settle_capacity(ledger, short).unwrap()
  assert_true(refusal is Err(Execution(Physical(ExecutionLimit))))
  assert_eq(after_refusal, before_refusal)
  assert_eq(@strategy.next_captured_task(dag), Some(task))
  assert_false(@strategy.captured_task_completed(dag, task))
  let exact = @resources.reserve_capacity(ledger, 0L, spare).unwrap()
  let started = @local_driver.start_local_managed_dispatch_node(dispatch)
  let after_admission = @resources.ledger_usage(ledger)
  // The sibling constrains admission only. Growth and return use the same
  // original Task reservation under the existing run policy.
  @resources.settle_capacity(ledger, exact).unwrap()
  assert_eq(after_admission.reserved_execution_bytes, limits.execution_bytes)
  assert_eq(after_admission.attempts, before.attempts)
  assert_eq(after_admission.reserved_attempts, before.reserved_attempts + 1)
  started
}

///|
// Complete each checked predecessor in the original DAG. This records the
// import's receiving edge before the Model borrows the last Compute output.
fn open_combined_unit_model_input(
  dag : @strategy.CapturedDAG,
  occurrence : ClientInferOccurrence,
  sequences : Array[@execution.GeneratedSequence],
  execution : @execution.SequenceExecutionLimits,
  measure : @execution.FixedInputGuardMeasureLimits,
  predecessors : Array[CombinedModelPredecessor],
  model_boundary : CombinedSourceModelBoundary,
) -> (@local_query_time.ClientInferInputExecution, @execution.PreparedInferRows) raise {
  let graph = @strategy.captured_dag_graph(dag)
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let first = @strategy.captured_compute_first_task(dag)
  let compute_sequences = sequences[first:].to_owned()
  let remaining = Array::makei(compute_sequences.length(), slot => {
    first + slot >= occurrence.task
  })
  let preparation = @local_driver.prepare_local_dispatch_plan(
    graph,
    registry,
    registration,
    compute_sequences,
    execution,
    measure,
    100,
    coverage=@local_driver.CombinedPrepared(graph, remaining[:]),
    managed_capacity={
      contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
      max_rows: execution.rows.max_rows,
      max_value_bytes: measure.max_bytes,
      common_fragment: None,
    },
    inputs=Some((@local.local_default_import_limits(execution, measure), None)),
  ).unwrap()
  let installed = @local_driver.bind_local_dispatch_plan(
    @host_driver.open_dispatch_driver(dag),
    preparation,
    offer=@local_driver.ManagedOffer,
  ).unwrap()
  let completed_predecessors : Map[
    Int32,
    (@execution.ManagedCompletedOutput[Int32], @execution.CompletedOutput),
  ] = Map([])
  let borrow = task => completed_predecessors.get(task)
  while @strategy.next_captured_task(dag) is Some(task) &&
        task < occurrence.task {
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let origins = @strategy.graph_task_input_origins(graph, task).unwrap()
    let inputs = Array::makei(origins.length(), slot => {
      @strategy.captured_task_input(
        dag,
        task,
        10000,
        20000,
        input_index=slot,
        borrow_managed=Some(borrow),
      ).unwrap()
    })
    for port in occurrence.input.provenance.result_imports() {
      if port.receiver.consumer != task {
        continue
      }
      let slot = port.receiver.input
      let original = inputs[slot]
      let edge = @strategy.graph_data_at(graph, port.edge_index).unwrap()
      let source = @execution.producer_read_original_output(original).unwrap()
      let producer = @strategy.graph_task_owner(
        graph,
        @strategy.data_edge_producer(edge),
      ).unwrap()
      // The checked Result import is bound at its declared input even when
      // the managed provider exposes that receiving slot as an operand.
      let foreign = @execution.bind_completed_input(
        owner,
        @execution.producer_read_input_index(original),
        producer,
        source,
      ).unwrap()
      let foreign = @execution.prepare_producer_read(
        owner, foreign, 10000, 20000,
      ).unwrap()
      let binding = @strategy.captured_managed_operation_input_binding(
        dag,
        slot,
        @execution.ordinary_relation_input_binding(original),
      ).unwrap()
      assert_true(
        @execution.managed_input_binding_matches_ordinary_read(
          binding, original,
        ),
      )
      assert_false(
        @execution.managed_input_binding_matches_ordinary_read(binding, foreign),
      )
    }
    // The installed Local task reuses the actual edge Readers above. Its
    // bounded provider owns admission, capacity growth and Task completion.
    let available = Array::make(
      origins.length(),
      @local_driver.local_managed_captured_relation_input(),
    )
    let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        available[:],
        @execution.process_managed_obligations(owner),
        0L,
      )
      .unwrap()
      .unwrap()
    @strategy.select_captured_managed_registration(dag, task, registration).unwrap()
    let started = if model_boundary is ModelRequest {
      start_combined_unit_predecessor_at_capacity(dag, task, dispatch)
    } else {
      @local_driver.start_local_managed_dispatch_node(dispatch)
    }
    let operations = match started {
      Ok(value) => value
      Err(Execution(Physical(ExecutionLimit))) =>
        fail(
          "the original Local predecessor reached its execution limit at admission",
        )
      Err(Execution(Physical(RetentionLimit))) =>
        fail(
          "the original Local predecessor reached its retention limit at admission",
        )
      Err(Execution(ForeignCandidate)) =>
        fail(
          "the original Local predecessor did not admit its registered receiving inputs",
        )
      Err(Execution(_)) =>
        fail(
          "the original Local predecessor refused managed execution admission",
        )
      Err(_) =>
        fail(
          "the original Local predecessor could not prepare managed dispatch",
        )
    }
    let payload_live = Ref(true)
    predecessors.push({ operations, payload_live, })
    assert_eq(operations.inputs.length(), 0)
    assert_eq(operations.retained_inputs.length(), 0)
    let ledger = @strategy.captured_dag_ledger(dag)
    let before_execution = @resources.ledger_usage(ledger)
    (operations.execute)().unwrap()
    if model_boundary is ModelRequest {
      let executed = @resources.ledger_usage(ledger)
      assert_eq(executed.attempts, before_execution.attempts + 1)
      assert_eq(
        executed.reserved_attempts,
        before_execution.reserved_attempts - 1,
      )
    }
    let current = () => payload_live.val
    (operations.prepare_finalization)(task, operations.storage_bytes, current).unwrap()
    for _ in 0..<10000 {
      if (operations.advance_finalization)(31).unwrap().complete {
        break
      }
    } nobreak {
      fail("the original Local predecessor must finalize its managed output")
    }
    assert_true((operations.settle)().unwrap() is InputsReturned)
    let managed = (operations.complete)(task, operations.storage_bytes, current).unwrap()
    let completed = (operations.publication_output)(managed).unwrap()
    let target = @strategy_view.graph_task_target(graph, task).unwrap()
    assert_true(@strategy.captured_task_completed(dag, task))
    assert_true(
      @strategy.captured_managed_task_output_matches(dag, task, target, managed),
    )
    completed_predecessors[task] = (managed, completed)
  }
  let slot = client_infer_occurrence_operand_slot(occurrence).unwrap()
  let edge = client_infer_checked_receiving_edge(occurrence).unwrap()
  assert_eq(@strategy.next_captured_task(dag), Some(occurrence.task))
  let inputs = Array::makei(
    @strategy.graph_task_input_count(graph, occurrence.task).unwrap(),
    index => {
      let read = @strategy.captured_task_input(
        dag,
        occurrence.task,
        10000,
        20000,
        input_index=index,
        data_index=if index == slot { edge } else { -1 },
        borrow_managed=Some(borrow),
      ).unwrap()
      @local.managed_provider_relation_input(read)
    },
  )
  let active = @local_query_time.start_client_composed_infer_input(
    occurrence,
    sequences[occurrence.task],
    inputs,
    execution,
    measure,
    {
      max_items: 100,
      max_work: 100000,
      max_frames: 100,
      max_workspace_slots: 10000,
      values: { max_nodes: 10000, max_depth: 64, max_text_bytes: 20000, },
      logical: {
        max_input_rows: 100L,
        max_value_bytes: 20000L,
        max_live_value_bytes: 100000L,
        max_work: 100000L,
      },
    },
  ).unwrap()
  for _ in 0..<10000 {
    match @local_query_time.advance_client_infer_input(active, 31).unwrap() {
      @local_query_time.Complete(rows, ..) => {
        let completed = @local_query_time.client_infer_completed_input(active).unwrap()
        assert_true(
          @strategy.captured_operand_completion_matches(
            dag,
            occurrence.input.provenance,
            occurrence.task,
            completed,
          ),
        )
        for port in occurrence.input.provenance.result_imports() {
          if port.receiver.consumer < occurrence.task {
            assert_true(
              @strategy.captured_result_input_reaches_task(
                dag,
                occurrence.input.provenance,
                port.edge_index,
                occurrence.task,
                64,
                10000,
              ),
            )
          }
        }
        assert_true(
          @execution.prepared_infer_rows_matches_completed_input(
            rows, completed,
          ),
        )
        return (active, rows)
      }
      @local_query_time.Continue(..) => ()
      _ => fail("the Model must map its original Compute completion")
    }
  }
  fail("Model mapping exceeded the fixture work envelope")
}

///|
fn close_combined_unit_model_input(
  input : @local_query_time.ClientInferInputExecution,
) -> Bool {
  @local_query_time.cancel_client_infer_input(input) |> ignore
  @local_query_time.cleanup_client_infer_input(input) is Ok(true)
}

///|
fn check_combined_unit_model_request(
  dag : @strategy.CapturedDAG,
  plan : ClientInferPlanGraph,
  sequences : Array[@execution.GeneratedSequence],
  receiving : @execution.ProducerRead,
  ancestry : ClientInferComposedSources,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  authority : String,
  original : (ClientEffectLocalResultArtifact, ClientEffectLocalManifest),
  expected_text : String,
  execution : @execution.SequenceExecutionLimits,
  measure : @execution.FixedInputGuardMeasureLimits,
  predecessors : Array[CombinedModelPredecessor],
  model_boundary : CombinedSourceModelBoundary,
) -> Unit raise {
  let occurrence = plan.occurrence
  let (mapped_input, mapped) = open_combined_unit_model_input(
    dag, occurrence, sequences, execution, measure, predecessors, model_boundary,
  )
  defer close_combined_unit_model_input(mapped_input) |> ignore
  let completed = @local_query_time.client_infer_completed_input(mapped_input).unwrap()
  let receipt = combined_unit_model_input_receipt(
    completed,
    execution.rows.input_values,
  )
  defer @execution.cancel_completed_relation_export_receipt(receipt)
  let producer = @execution.producer_read_original_output(receiving).unwrap()
  let (artifact, manifest) = original
  guard artifact.source is ResultSource(borrow, _) else {
    fail("the checked receiver must read the original Result Artifact")
  }
  let original_output = @strategy.captured_any_result_borrow_export_original_output(
    borrow,
    artifact.export_receipt,
  ).unwrap()
  assert_true(
    @execution.completed_output_occurrences_same(
      @execution.completed_output_original_occurrence(original_output),
      @execution.producer_read_source_occurrence(receiving),
    ),
  )
  if @strategy.captured_any_result_borrow_cell_output(borrow) is None &&
    !@strategy.captured_any_result_borrow_requires_managed_export(borrow) {
    assert_true(
      @strategy.captured_any_result_borrow_export_original_output(
        borrow, receipt,
      )
      is None,
    )
  }
  assert_true(
    issue_client_infer_occurrence_call_scope(
      plan.occurrence,
      plan,
      producer,
      receipt,
      100000,
      10000,
      100,
      sources=Some(ancestry),
    )
    is Err(ForeignInput),
  )
  let original_input = @local_query_time.client_infer_completed_result_artifact_input(
    mapped_input, occurrence, plan, 0, artifact, manifest,
  ).unwrap()
  assert_eq(
    client_infer_result_artifact_input_binding(
      original_input, occurrence, completed,
    ).unwrap(),
    ("rows", client_effect_local_result_artifact_cid(artifact)),
  )
  if ancestry.inputs.length() > 1 {
    assert_true(
      issue_client_infer_occurrence_call_scope(
        occurrence,
        plan,
        completed,
        receipt,
        100000,
        10000,
        100,
        sources=Some(ancestry),
      )
      is Err(ForeignInput),
    )
  }
  let scope = match
    issue_client_infer_occurrence_call_scope(
      plan.occurrence,
      plan,
      completed,
      receipt,
      100000,
      10000,
      100,
      sources=Some(ancestry),
      result_inputs=[original_input],
    ) {
    Ok(value) => value
    Err(ForeignInput) =>
      fail(
        "the checked predecessor and its original Sources must enter Model Scope",
      )
    Err(_) => fail("the checked Model Scope must issue")
  }
  let snapshot_wire = client_infer_call_scope_snapshot(scope).unwrap()
  guard @json.parse(snapshot_wire) is Object(snapshot) &&
    snapshot["sources"] is Array(originals) else {
    fail("original Model Scope snapshot")
  }
  assert_eq(originals.length(), ancestry.inputs.length())
  guard snapshot["result_inputs"] is Array(stored) else {
    fail("original Model Scope retained its inherited Result port")
  }
  assert_eq(stored.length(), 1)
  let reader = prepare_client_infer_effect_result_reader(
    plan.occurrence,
    0,
    artifact,
    manifest,
  ).unwrap()
  let available = Ref(true)
  let compiled = client_effect_allowed_component_run(allowed, None)
  let read_saved = (wire, available) => {
    read_client_infer_saved_call_scope(
      compiled,
      definition,
      plan.occurrence,
      plan,
      wire,
      authority,
      available,
    )
  }
  let saved = read_saved(snapshot_wire, () => available.val).unwrap()
  let restored_input = restore_effect_result_artifact_input(
    saved, completed, 0, artifact, manifest,
  ).unwrap()
  let rebound = restore_client_infer_call_scope(
    saved,
    completed,
    receipt,
    sources=Some(ancestry),
    result_inputs=[restored_input],
  ).unwrap()
  assert_eq(client_infer_call_scope_snapshot(rebound).unwrap(), snapshot_wire)
  for index, original in ancestry.inputs {
    assert_true(physical_equal(rebound.sources[index], original.observation))
  }
  assert_true(
    restore_client_infer_call_scope(
      saved,
      producer,
      receipt,
      sources=Some(ancestry),
      result_inputs=[restored_input],
    )
    is Err(ForeignInput),
  )
  if ancestry.inputs.length() > 1 {
    assert_true(
      restore_client_infer_call_scope(
        saved,
        completed,
        receipt,
        sources=Some(swap_infer_source_receipt_slots(ancestry)),
        result_inputs=[restored_input],
      )
      is Err(ForeignInput),
    )
  }
  let imported = Json::object({
    "name": Json::string("foreign_rows"),
    "result_artifact_cid": Json::string(
      client_effect_local_result_artifact_cid(artifact),
    ),
    "producer_local_manifest_cid": Json::string(
      client_effect_local_manifest_cid(manifest),
    ),
  })
  for
    (field, changed, fault) in [
      ("extra", Json::null(), "unknown field"),
      ("result_inputs", Json::null(), "non-array Result imports"),
      ("result_inputs", Json::array([]), "missing Result imports"),
      ("result_inputs", Json::array([imported]), "foreign import alias"),
    ] {
    let malformed = snapshot.copy()
    malformed[field] = changed
    let wire = @canonical.stringify_value(
      @canonical.from_json(Json::object(malformed), 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    if !(read_saved(wire, () => true) is Err(ForeignInput)) {
      fail("saved Model Scope must refuse " + fault)
    }
  }
  assert_true(!originals.is_empty())
  let missing_sources = snapshot.copy()
  missing_sources["sources"] = Json::array([])
  let missing_sources_wire = @canonical.stringify_value(
    @canonical.from_json(Json::object(missing_sources), 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  // A bound all-Result Scope can carry its ancestry in the producer manifest.
  // Restoring this Scope must still match the actual nonempty Source custody.
  match read_saved(missing_sources_wire, () => true) {
    Err(ForeignInput) => ()
    Ok(incomplete) =>
      assert_true(
        restore_client_infer_call_scope(
          incomplete,
          completed,
          receipt,
          sources=Some(ancestry),
          result_inputs=[restored_input],
        )
        is Err(ForeignInput),
      )
    Err(_) => fail("unexpected refusal for missing Source originals")
  }
  if originals.length() > 1 {
    let out_of_order = snapshot.copy()
    out_of_order["sources"] = Json::array(originals.rev())
    let swapped_wire = @canonical.stringify_value(
      @canonical.from_json(Json::object(out_of_order), 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    let refusal = read_saved(swapped_wire, () => true)
    assert_true(
      refusal is Err(ForeignInput) ||
      refusal
      is Err(
        Evidence(@publication.RunEvidenceReferenceMismatch("source_evidence")),
      ),
    )
  }
  let checks = Ref(0)
  assert_true(
    read_saved(snapshot_wire, () => {
      checks.val += 1
      checks.val == 1
    })
    is Err(ForeignInput),
  )
  assert_eq(checks.val, 2)
  available.val = false
  assert_true(
    read_saved(snapshot_wire, () => available.val) is Err(ForeignOwner),
  )
  assert_true(client_infer_call_scope_snapshot(rebound) is Err(ForeignInput))
  assert_true(
    restore_client_infer_call_scope(
      saved,
      completed,
      receipt,
      sources=Some(ancestry),
    )
    is Err(ForeignInput),
  )
  assert_true(client_infer_effect_result_reader_retained(reader))
  assert_true(client_infer_call_scope_generation_available(scope))
  let calls = Ref(0)
  let original_inputs = Ref(false)
  let provider = @model.install_model_provider("models/fixture", request => {
    calls.val += 1
    original_inputs.val = request.inputs.length() == 1 &&
      request.inputs[0].0 == "text" &&
      @values.canonical_scalar_text(request.inputs[0].1, 100) ==
      Some(expected_text)
    Err(@model.Refusal)
  }).unwrap()
  let active = @model.start_model_execution(
    mapped,
    provider,
    client_infer_plan_graph_request_cid(plan),
    {
      max_items: 10,
      max_work: 100000,
      max_request_bytes: 10000L,
      max_response_bytes: 10000L,
      value_limits: { max_nodes: 1000, max_depth: 20, max_text_bytes: 10000, },
      ledger: {
        planning_work: 100000,
        attempts: 10,
        holdings: 10,
        transfer_bytes: 1000000L,
        retained_bytes: 1000000L,
        execution_bytes: 1000000L,
      },
    },
    call_scope=Some(scope),
  ).unwrap()
  for _ in 0..<100000 {
    match @model.advance_model_execution(active, 31).unwrap() {
      @model.Continue(_, _) | @model.Waiting(_, _) | @model.AwaitIo(_, _) => ()
      _ => break
    }
  }
  assert_eq(calls.val, 1)
  assert_true(original_inputs.val)
  @model.request_model_cancel(active) |> ignore
  assert_true(@model.cleanup_model_execution(active) is Ok(true))
  assert_true(close_combined_unit_model_input(mapped_input))
}

///|
priv enum CombinedSourceModelBoundary {
  NoModel
  BeforeModel
  ModelRequest
  AfterModel
}

///|
fn combined_source_unit_completed_fixture(
  foreign_controls~ : Bool = false,
  canonical_request~ : Bool = false,
  early_unit~ : Bool = false,
  model_boundary~ : CombinedSourceModelBoundary = NoModel,
  late_run_binding~ : Bool = false,
  reuse_export~ : Bool = false,
  saved_artifact_scope~ : Bool = false,
  saved_artifact_controls~ : Bool = false,
  shared_ancestry~ : Bool = false,
  construction_geometry~ : Bool = false,
  catalog_guard~ : Bool = false,
  artifact_geometry~ : Bool = false,
  model_scope_imports~ : Bool = false,
  model_scope_backing~ : Bool = false,
  two_result_ports~ : Bool = false,
  host_prefix_inputs~ : Bool = false,
  single_source~ : Bool = false,
  direct_source~ : Bool = false,
  listing_extent~ : Bool = false,
  preconsumer_sources~ : Bool = false,
  preconsumer_other_run~ : Bool = false,
  finished_result_loan~ : Bool = false,
) -> Unit raise {
  let consumer_model = !(model_boundary is NoModel)
  let model_columns = model_boundary is ModelRequest
  let single_source = single_source || direct_source
  let document =
    #|{"version":"actql/0.1","id":"combined-source-unit","stages":[{"id":"joined","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"from":"left_rows","steps":[{"join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"value":"left.id"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"joined":{"from":{"stage":"joined","result":"out"}}}}
  let base_environment = if canonical_request {
    canonical_source_request_test_environment()
  } else {
    admit_client_check_environment(
      bound_effect_source_environment,
      "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    ).unwrap()
  }
  let environment = if consumer_model {
    client_composed_effect_test_environment(base_environment)
  } else {
    base_environment
  }
  let document = if consumer_model {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[0] is Object(producer) else {
      fail("original joined producer")
    }
    if model_columns {
      guard producer["steps"] is Array(steps) &&
        steps[0] is Object(join_step) &&
        join_step["join"] is Object(join) else {
        fail("original JOIN")
      }
      join["select"] = @json.parse(
        "{\"value\":\"left.id\",\"other\":\"right.amount\"}",
      )
      producer["results"] = @json.parse(
        "{\"out\":{\"from\":\"selected\",\"fields\":[\"value\",\"other\"]}}",
      )
    }
    if single_source {
      guard producer["inputs"] is Object(inputs) else {
        fail("original Source input")
      }
      inputs.remove("right_rows") |> ignore
      if direct_source {
        producer["steps"] = @json.parse(
          "[{\"filter\":\"id >= 0\"},{\"select\":[\"id\"],\"as\":\"selected\"}]",
        )
        producer["results"] = @json.parse(
          "{\"out\":{\"from\":\"selected\",\"fields\":[\"id\"]}}",
        )
      } else {
        producer["steps"] = @json.parse(
          "[{\"select\":[{\"value\":\"id\"}],\"as\":\"selected\"}]",
        )
      }
    }
    let effects = producer["effects"]
    producer.remove("effects") |> ignore
    let next = @json.parse(
      "{\"id\":\"model\",\"inputs\":{\"rows\":{\"result\":{\"stage\":\"joined\",\"result\":\"out\"}}},\"steps\":[{\"derive\":{\"text\":{\"literal\":\"later\"},\"model_key\":{\"literal\":\"joined-key\"}}},{\"assert_rows\":{\"unique_by\":[\"model_key\"]},\"as\":\"keyed\"},{\"infer\":{\"contract\":\"model-task:risk-score.v1\",\"key\":\"model_key\",\"input\":{\"text\":{\"field\":\"text\"}}},\"as\":\"inferred\"},{\"join\":{\"with\":\"keyed\",\"kind\":\"inner\",\"on\":[{\"left\":\"model_key\",\"right\":\"model_key\"}],\"max_output_rows\":4,\"select\":{\"value\":\"right.value\",\"outcome\":\"left.outcome\"}},\"as\":\"selected\"}],\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"value\",\"outcome\"]}}}",
    )
    guard next is Object(next_fields) else { fail("original later Model") }
    if direct_source {
      guard next_fields["steps"] is Array(steps) &&
        steps[3] is Object(last) &&
        last["join"] is Object(join) else {
        fail("original direct Source Model result")
      }
      join["select"] = @json.parse(
        "{\"value\":\"right.id\",\"outcome\":\"left.outcome\"}",
      )
    }
    if model_columns {
      guard next_fields["steps"] is Array(steps) &&
        steps[0] is Object(first) &&
        first["derive"] is Object(derived) else {
        fail("original Model input")
      }
      derived["text"] = @json.parse(
        "{\"concat\":[{\"cast\":{\"value\":{\"field\":\"value\"},\"target\":{\"type\":\"string\"}}},{\"literal\":\"|\"},{\"cast\":{\"value\":{\"field\":\"other\"},\"target\":{\"type\":\"string\"}}}]}",
      )
    }
    if two_result_ports {
      next_fields["inputs"] = @json.parse(
        "{\"rows\":{\"result\":{\"stage\":\"joined\",\"result\":\"out\"}},\"other_rows\":{\"result\":{\"stage\":\"joined\",\"result\":\"out\"}}}",
      )
      next_fields["from"] = Json::string("rows")
      guard next_fields["steps"] is Array(steps) else {
        fail("two original ports")
      }
      let joined = @json.parse(
        "{\"join\":{\"with\":\"other_rows\",\"kind\":\"inner\",\"on\":[{\"left\":\"value\",\"right\":\"value\"}],\"max_output_rows\":4,\"select\":{\"value\":\"left.value\"}},\"as\":\"paired\"}",
      )
      next_fields["steps"] = Json::array([joined] + steps)
    }
    next_fields["effects"] = effects
    stages.push(next)
    program["results"] = @json.parse(
      "{\"published\":{\"from\":{\"stage\":\"model\",\"result\":\"out\"}}}",
    )
    Json::object(program).stringify()
  } else {
    document
  }
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    if canonical_request {
      canonical_source_request_test_document(document)
    } else {
      document
    },
    Json,
    environment,
    None,
    [],
    client_standard_effect_computation_limits(),
  ).unwrap()
  let (allowed, definition) = combined_unit_model_compilation(
    prepared, consumer_model,
  )
  let compilation = allowed.compilation
  let infers = compilation.compiled.infers
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  let result_port = @strategy_view.checked_unit_result_port(graph, 0, "out").unwrap()
  let result_target = @results.port_target(result_port)
  let producer_task = @strategy.graph_stage_target_task(graph, 0, result_target).unwrap()
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(
    Array::makei(client_direct_acquisition_occurrence_count(direct), i => {
      let (unit, input, _) = client_direct_acquisition_occurrence_at(direct, i).unwrap()
      (unit, input)
    }),
    if single_source {
      [(0, 0)]
    } else {
      [(0, 0), (0, 1)]
    },
  )
  let left_live = Ref(true)
  let right_live = Ref(true)
  let availability_checks = Ref(0)
  let left = combined_unit_whole_capture(
    prepared,
    left_live,
    0,
    original_catalog=catalog_guard,
    availability_checks=if construction_geometry {
      Some(availability_checks)
    } else {
      None
    },
  )
  let right = if single_source {
    left
  } else {
    combined_unit_whole_capture(
      prepared,
      right_live,
      1,
      original_catalog=catalog_guard,
      availability_checks=if construction_geometry {
        Some(availability_checks)
      } else {
        None
      },
    )
  }
  let selected = if single_source { [left] } else { [left, right] }
  let (captures, identities, originals, sources, logical) = if direct_source {
    let (capture, identity, requirement, observation, input) = effect_mixed_query_capture(
      prepared, 0, left_live,
    )
    (
      [capture],
      [identity],
      [QuerySourceOriginal(requirement)],
      [observation],
      [input],
    )
  } else {
    (
      selected.map(value => value.0),
      selected.map(value => value.1),
      selected.map(value => WholeSourceOriginal(value.2)),
      selected.map(value => value.3),
      selected.map(value => value.4),
    )
  }
  let authority = "sha256:" + "a".repeat(64)
  let policy = prepared_client_effect_publication_data_policy_cid(prepared).unwrap()
  let admission = client_effect_allowed_run_admission(allowed)
  if listing_extent {
    let limit = 16384
    let nodes = 1024
    let source = original_source_listing_fixture(sources[0], logical[0])
    let selected = sources.copy()
    selected[0] = source
    let needed = client_invocation_source_metadata_growth(
      selected, limit, nodes,
    ).unwrap()
    assert_true(needed > 0L)
    let issue = (actual, retained) => {
      let selected = selected.copy()
      selected[0] = actual
      if consumer_model {
        prepare_client_effect_source_unit_inputs(
          prepared,
          compilation,
          admission,
          definition,
          direct,
          captures,
          identities,
          originals,
          selected,
          logical,
          authority,
          policy,
          limit,
          nodes,
          20,
          retained_source_metadata=retained,
        ).map(value => value.source.receipts[0].evidence)
      } else {
        prepare_client_effect_direct_sources_publication(
          prepared,
          compilation,
          admission,
          definition,
          direct,
          captures,
          identities,
          originals,
          selected,
          logical,
          authority,
          policy,
          "2026-11-11T00:00:01.000Z",
          "2026-11-11T00:00:02.000Z",
          limit,
          nodes,
          20,
          retained_source_metadata=retained,
        ).map(value => value.source.original.receipts[0].evidence)
      }
    }
    // The first overrun must be determined from the original sealed wire.
    // Compare the two adjacent inputs through the real invocation gate too.
    let seal = count => {
      original_source_listing_fixture(sources[0], logical[0], count~)
    }
    let mut low = 1
    let mut high = 256
    while high - low > 1 {
      let middle = (low + high) / 2
      let (bytes, _, _) = @publication.run_evidence_value_wire_usage(
        seal(middle),
      ).unwrap()
      if bytes <= limit {
        low = middle
      } else {
        high = middle
      }
    }
    let fitting = seal(low)
    let overflowing = seal(high)
    let (fit_bytes, fit_nodes, _) = @publication.run_evidence_value_wire_usage(
      fitting,
    ).unwrap()
    let (over_bytes, _, _) = @publication.run_evidence_value_wire_usage(
      overflowing,
    ).unwrap()
    assert_true(fit_bytes <= limit && fit_nodes <= nodes && over_bytes > limit)
    assert_true(issue(fitting, 0L) is Ok(_))
    assert_true(
      issue(overflowing, 0L) is Err(@publication.RunEvidenceInvalidWire),
    )
    println(
      "16 KiB Source: " +
      low.to_string() +
      " rows " +
      fit_bytes.to_string() +
      " B; " +
      high.to_string() +
      " rows " +
      over_bytes.to_string() +
      " B",
    )
    assert_true(physical_equal(issue(source, needed).unwrap(), source))
    assert_true(
      issue(source, needed - 1L) is Err(@publication.RunEvidenceInvalidWire),
    )
    let foreign = original_source_listing_fixture(
      sources[0],
      logical[0],
      authority_scope_cid="sha256:" + "c".repeat(64),
    )
    assert_true(
      issue(foreign, needed)
      is Err(@publication.RunEvidenceReferenceMismatch("source_evidence")),
    )
  }
  let publication = if consumer_model {
    assert_true(
      prepare_client_effect_direct_sources_publication(
        prepared,
        compilation,
        admission,
        definition,
        direct,
        captures,
        identities,
        originals,
        sources,
        logical,
        authority,
        policy,
        "2026-11-11T00:00:01.000Z",
        "2026-11-11T00:00:02.000Z",
        100000,
        10000,
        100,
        retained_source_metadata=0L,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("model_capture")),
    )
    None
  } else {
    Some(
      prepare_client_effect_direct_sources_publication(
        prepared,
        compilation,
        admission,
        definition,
        direct,
        captures,
        identities,
        originals,
        sources,
        logical,
        authority,
        policy,
        "2026-11-11T00:00:01.000Z",
        "2026-11-11T00:00:02.000Z",
        100000,
        10000,
        100,
        retained_source_metadata=0L,
      ).unwrap(),
    )
  }
  let retention = @publication.issue_result_retention_for_data_policy(
    product_expiry_original_retention(product_test_originals()),
    policy,
    100000,
    10000,
    100,
  ).unwrap()
  let legacy = issue_client_whole_native_effect_source_unit(
    prepared,
    direct,
    0,
    left.0,
    left.1,
    left.2,
    left.4,
    left.3,
    authority,
    retention,
    100000,
    10000,
    100,
  )
  let mut construction = None
  let combined = if consumer_model || late_run_binding {
    let originals = prepare_client_effect_source_unit_inputs(
      prepared,
      compilation,
      admission,
      definition,
      direct,
      captures,
      identities,
      originals,
      sources,
      logical,
      authority,
      policy,
      100000,
      10000,
      100,
      retained_source_metadata=0L,
    ).unwrap()
    if construction_geometry {
      let before = availability_checks.val
      construction = Some(
        client_effect_source_unit_construction_geometry(
          originals, 0, retention, 100000, 10000, 100,
        ).unwrap(),
      )
      assert_eq(availability_checks.val, before)
    }
    prepare_client_effect_source_unit(
      originals, 0, retention, 100000, 10000, 100,
    ).unwrap()
  } else {
    prepare_client_effect_combined_source_unit(
      publication.unwrap(),
      0,
      retention,
      100000,
      10000,
      100,
    ).unwrap()
  }
  if single_source && !direct_source {
    let legacy = legacy.unwrap()
    let quote = client_effect_source_unit_construction_geometry(
      combined.original,
      0,
      retention,
      100000,
      10000,
      100,
    ).unwrap()
    assert_eq(quote.filter(body => body.0 == "acquisition_scope").length(), 1)
    assert_eq(combined.contributions.length(), 1)
    assert_eq(combined.invocation.wire, legacy.invocation.wire)
    assert_eq(
      @publication.publication_contract_json(combined.scope),
      @publication.publication_contract_json(legacy.scope),
    )
    assert_eq(
      @publication.publication_contract_json(combined.relations[0]),
      @publication.publication_contract_json(legacy.relation),
    )
    assert_eq(
      @publication.publication_contract_json(combined.contributions[0].ordering),
      @publication.publication_contract_json(legacy.ordering),
    )
    assert_eq(
      @publication.publication_contract_json(
        combined.contributions[0].retention,
      ),
      @publication.publication_contract_json(legacy.retention),
    )
  } else if !direct_source {
    assert_true(legacy is Err(Invocation(MissingUnit)))
  }
  if catalog_guard {
    let calls = Ref(0)
    let declined = client_effect_combined_source_unit_catalog_bodies(
      combined,
      100000,
      10000,
      100,
      before_body=Some(fn(_, _, _) {
        calls.val += 1
        false
      }),
    )
    assert_true(declined is Err(Dependency(BudgetExceeded)))
    assert_eq(calls.val, 1)
    let geometries : Array[(Int32, Int32, Int32)] = []
    let body_result = client_effect_combined_source_unit_catalog_bodies(
      combined,
      100000,
      10000,
      100,
      before_body=Some(fn(bytes, nodes, depth) {
        geometries.push((bytes, nodes, depth))
        true
      }),
    )
    let bodies = match body_result {
      Ok(value) => value
      Err(issue) =>
        fail("original Catalog body issue: " + @debug.to_string(issue))
    }
    assert_true(bodies.length() > 0)
    assert_eq(bodies.length(), geometries.length())
    let sources = bodies.filter(body => body.0 == "source_contract")
    assert_false(sources.is_empty())
    for (_, cid, wire) in sources {
      assert_true(bodies.contains(("source_view_contract", cid, wire)))
      assert_eq(
        @publication.captured_effect_dependency_body_cid(
          @publication.admit_catalog_effect_dependency_body(
            "source_contract", wire, 100000, 10000, 100,
          ).unwrap(),
        ),
        cid,
      )
    }
    for index in 0..<bodies.length() {
      assert_eq(@utf8.encode(bodies[index].2).length(), geometries[index].0)
      assert_true(geometries[index].1 > 0 && geometries[index].2 > 0)
    }
  }
  if construction is Some(shapes) {
    let expected : Map[String, Int32] = Map([])
    for (kind, geometry) in shapes {
      let extra = if kind == "request_values" || kind == "local_computation" {
        0
      } else {
        let field = @publication.publication_contract_identity_field_for_name(
          kind,
        ).unwrap()
        @utf8.encode(
          ",\"" +
          field +
          "\":\"" +
          @publication.publication_contract_identity(definition) +
          "\"",
        ).length()
      }
      expected[kind] = expected.get(kind).unwrap_or(0) + geometry.bytes + extra
    }
    let actual : Map[String, Int32] = Map([])
    let append = (kind : String, wire : String) => {
      actual[kind] = actual.get(kind).unwrap_or(0) + @utf8.encode(wire).length()
    }
    append(
      "acquisition_scope",
      @publication.publication_contract_json(combined.scope),
    )
    append("local_computation", combined.invocation.wire)
    for part in combined.contributions {
      append("request_values", @encode.document_text(part.request))
      for
        (kind, contract) in [
          ("acquisition_relation", part.relation),
          ("ordering_evidence", part.ordering),
          ("acquisition_scope", part.scope),
        ] {
        append(kind, @publication.publication_contract_json(contract))
      }
      if !physical_equal(part.retention, retention) {
        append(
          "result_retention_policy",
          @publication.publication_contract_json(part.retention),
        )
      }
    }
    assert_eq(expected.length(), actual.length())
    for (kind, size) in expected {
      assert_eq(actual.get(kind), Some(size))
    }
  }
  if canonical_request {
    for part in combined.contributions {
      assert_canonical_source_request_test_body(part.request, part.request_cid)
    }
  }
  assert_eq(combined.contributions.length(), selected.length())
  assert_eq(
    combined.contributions.map(value => value.slot),
    if single_source {
      [0]
    } else {
      [0, 1]
    },
  )
  let wrong_unit = if consumer_model {
    prepare_client_effect_source_unit(
      combined.original,
      1,
      retention,
      100000,
      10000,
      100,
    )
  } else {
    prepare_client_effect_combined_source_unit(
      publication.unwrap(),
      1,
      retention,
      100000,
      10000,
      100,
    )
  }
  assert_true(wrong_unit is Err(_))
  assert_true(
    prepare_client_effect_source_unit_inputs(
      prepared,
      compilation,
      admission,
      definition,
      direct,
      [right.0, left.0],
      identities,
      originals,
      sources,
      logical,
      authority,
      policy,
      100000,
      10000,
      100,
      retained_source_metadata=0L,
    )
    is Err(_),
  )
  if !single_source {
    assert_true(
      prepare_client_effect_source_unit_inputs(
        prepared,
        compilation,
        admission,
        definition,
        direct,
        [left.0],
        [left.1],
        [originals[0]],
        [left.3],
        [left.4],
        authority,
        policy,
        100000,
        10000,
        100,
        retained_source_metadata=0L,
      )
      is Err(_),
    )
  }
  let root = @strategy.graph_task_owner(graph, producer_task).unwrap()
  let assets = client_local_product_assets()
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequences = @local_query_time.prepare_client_effect_local_sequences(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequence = sequences[producer_task]
  let execution = string_try_number_execution_limits()
  let measure : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let (child, source_results) = if direct_source {
    (None, [])
  } else {
    let step = @execution.generated_sequence_step_index_at(sequence, 0).unwrap()
    if !single_source {
      assert_eq(
        direct.bindings,
        [0, 1].map(operand => {
          let slot = @strategy_view.graph_task_operation_receiving_slot(
            graph, producer_task, root, step, operand,
          ).unwrap()
          SupplyPort(producer_task, slot)
        }),
      )
    }
    let reads = captures.mapi((index, captured) => {
      let bound = @query.bind_captured_source_operation(
        captured, root, step, index,
      ).unwrap()
      @execution.prepare_producer_read(root, bound, 10000, 20000).unwrap()
    })
    let provider = @local.local_bounded_relation_provider(
      execution, measure, sequence,
    ).unwrap()
    let child = @local.start_managed_provider_with_inputs_and_execution(
      provider,
      sequence,
      reads.map(@local.managed_provider_relation_input),
      100,
      20000,
      execution,
    ).unwrap()
    let mut completed = None
    for _ in 0..<10000 {
      match @local.advance_managed_provider(child, 31).unwrap() {
        @local.Complete(output, ..) => {
          completed = Some(output)
          break
        }
        @local.Continue(..) | @local.Settling(_, ..) => ()
        _ => fail("same original JOIN must complete")
      }
    }
    let output = completed.unwrap()
    assert_true(
      @execution.completed_cell(output, 0, if model_columns { 1 } else { 0 })
      is Some(Number(1.0)),
    )
    let bindings = reads.mapi((index, read) => {
      (step, index, @execution.fixed_completed_relation_read(read))
    })
    let proof = @execution.retain_completed_fixed_segment_inputs(
      output, sequence, bindings, 100000,
    ).unwrap()
    (Some(child), [(producer_task, sequence, bindings, proof)])
  }
  let bound = bind_prepared_client_effect_run(prepared, admission, definition).unwrap()
  let execution_bytes = if model_columns {
    @local_query_time.client_local_preparation_initial_limits(
      @local_query_time.client_local_resource_policy(),
    ).unwrap().execution_bytes
  } else {
    10000000L
  }
  let ledger = @resources.create_ledger({
    planning_work: 100000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 10000000L,
    retained_bytes: 10000000L,
    execution_bytes,
  }).unwrap()
  let reads = originals.mapi((index, original) => {
    let (route, owner) = match original {
      QuerySourceOriginal(requirement) => {
        let query = @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        )
        (
          @acquisition.QueryRoute(@query.query_sequence_requirement(query)),
          @query.query_sequence_owner(query),
        )
      }
      WholeSourceOriginal(original) => {
        let (_, _, task) = client_direct_acquisition_occurrence_at(
          direct, index,
        ).unwrap()
        (
          @acquisition.WholeInputRoute(original),
          @strategy.graph_task_owner(graph, task).unwrap(),
        )
      }
    }
    let limits = client_standard_values_sequence_limits()
    let assessment = @planning.assess_checked_source_pushdown(
      route,
      owner,
      None,
      {
        work: 1000000,
        bindings: limits.max_bindings,
        name_bytes: limits.max_name_bytes,
        expression: limits.expressions,
      },
    ).unwrap()
    match route {
      @acquisition.QueryRoute(query) =>
        @strategy_view.QueryRead(query, assessment, UnspecifiedQueryPlacement)
      @acquisition.WholeInputRoute(whole) =>
        @strategy_view.OriginalRead(whole, assessment)
    }
  })
  let selected = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let before_open = @resources.ledger_usage(ledger)
  assert_true(
    @strategy.open_source_inputs_effect_run_dag(
      prepared_client_effect_run_graph(bound),
      graph,
      [],
      ledger,
    )
    is Err(ForeignCapture),
  )
  assert_eq(@resources.ledger_usage(ledger), before_open)
  let run = @strategy.open_source_inputs_effect_run_dag(
    prepared_client_effect_run_graph(bound),
    selected,
    captures,
    ledger,
    source_results~,
  ).unwrap()
  let dag = @strategy.captured_effect_run_dag(run)
  let completed_producer = @strategy.graph_stage_target_task(
    @strategy.captured_dag_graph(dag),
    0,
    result_target,
  ).unwrap()
  assert_eq(completed_producer, producer_task)
  assert_true(@strategy.captured_task_completed(dag, completed_producer))
  if early_unit {
    // Same completed JOIN, before a final input owner exists. No new Result,
    // Run or Source is issued to supply this upstream Artifact.
    defer (if model_boundary is AfterModel || model_boundary is ModelRequest {
      // Preserve any primary failure in the fixture while draining its owner.
      @strategy.retire_captured_task_outputs(dag) |> ignore
    })
    assert_true(
      @strategy.pin_captured_completed_unit_results(dag, 0, 0, 65536)
      is Err(PreviewWorkLimit),
    )
    assert_true(
      @strategy.pin_captured_completed_unit_results(dag, 0, 10, 0)
      is Err(PreviewWorkLimit),
    )
    let max_pins = if finished_result_loan { 1 } else { 10 }
    let producer_pins = @strategy.pin_captured_completed_unit_results(
      dag, 0, max_pins, 65536,
    ).unwrap()
    let result_units = @strategy.checked_captured_effect_result_units(
      run, 65536, 64,
    ).unwrap()
    assert_false(result_units.matches(@strategy.captured_dag_graph(dag)))
    assert_true(result_units.matches_run_original(run))
    let unit = @strategy.borrow_captured_effect_acquired_unit_results(
      run, 0, producer_pins, result_units, max_pins,
    ).unwrap()
    if finished_result_loan {
      let cancelled = @strategy.borrow_captured_effect_acquired_unit_results(
        run, 0, producer_pins, result_units, max_pins,
      ).unwrap()
      let pin = @strategy.captured_completed_unit_result_at(producer_pins, 0).unwrap()
      for borrower in [cancelled, unit] {
        assert_true(
          physical_equal(
            @strategy.captured_effect_local_result_borrow(
              @strategy.captured_effect_local_unit_result_at(borrower, 0).unwrap(),
            ),
            pin,
          ),
        )
      }
      assert_true(
        @strategy.release_captured_effect_local_unit_inputs(cancelled),
      )
      assert_false(
        @strategy.release_captured_effect_local_unit_inputs(cancelled),
      )
      assert_true(
        @strategy.captured_completed_unit_result_at(producer_pins, 0) is Some(_),
      )
      assert_true(
        @strategy.pin_captured_completed_unit_results(dag, 0, 1, 65536)
        is Err(Physical(HoldingLimit)),
      )
    }
    assert_eq(@strategy.captured_effect_local_unit_result_count(unit), 1)
    assert_true(
      @strategy.captured_effect_local_unit_inputs_match_unit(
        unit,
        prepared.graph,
        0,
      ),
    )
    assert_false(
      @strategy.captured_effect_local_unit_inputs_match_unit(
        unit,
        prepared.graph,
        1,
      ),
    )
    assert_false(client_captured_effect_unit_is_literal(prepared, run, unit, 0))
    if preconsumer_sources {
      let provenance = client_effect_preconsumer_input_provenance(
        prepared, unit, run, 0,
      ).unwrap()
      assert_eq(provenance.direct_inputs.length(), 2)
      let slots = client_effect_preconsumer_direct_slots(
        provenance,
        combined.original.source.occurrences,
      ).unwrap()
      assert_eq(slots, [0, 1])
      assert_true(provenance.lookup_inputs.is_empty())
      let proof = (originals, fund) => {
        issue_completed_client_effect_unit_evidence(
          AcquiredProducer(provenance, originals, 100000),
          retention,
          100000,
          10000,
          100,
          fund,
        ).map(result => result.1.unwrap())
      }
      let funded = Ref(false)
      assert_true(
        proof([], (_, _, _) => {
          funded.val = true
          false
        })
        is Err(Invocation(MissingCapturedInput)),
      )
      assert_false(funded.val)
      let admitted = proof([OriginalDirect(combined.original)], (_, _, _) => {
        true
      }).unwrap()
      let expected = client_effect_combined_source_unit_dependency_bodies(
        combined,
      ).filter(body => body.0 == "source_evidence")
      assert_eq(expected.length(), 2)
      let observed : Array[(String, String, String)] = []
      each_client_effect_imported_dependency_body(admitted, (kind, cid, wire) => {
        if kind == "source_evidence" {
          observed.push((kind, cid, wire))
        }
      })
      assert_eq(observed, expected)
    }
    if preconsumer_other_run {
      let other_definition = issue_client_effect_run_definition(
        allowed, "combined-unit", "other-preconsumer-run", "2026-11-11T00:00:00.000Z",
        "2027-01-01T00:00:00.000Z",
      ).unwrap()
      let other_bound = bind_prepared_client_effect_run(
        prepared, admission, other_definition,
      ).unwrap()
      let other_captures = [
        combined_unit_whole_capture(prepared, Ref(true), 0).0,
        combined_unit_whole_capture(prepared, Ref(true), 1).0,
      ]
      let other = @strategy.open_source_inputs_effect_run_dag(
        prepared_client_effect_run_graph(other_bound),
        selected,
        other_captures,
        ledger,
      ).unwrap()
      let before_foreign = @resources.ledger_usage(ledger)
      assert_true(
        @strategy.borrow_captured_effect_acquired_unit_results(
          other, 0, producer_pins, result_units, max_pins,
        )
        is Err(ForeignCandidate),
      )
      assert_eq(@resources.ledger_usage(ledger), before_foreign)
      assert_true(
        client_effect_preconsumer_input_provenance(prepared, unit, other, 0)
        is Err(ForeignCapturedInput),
      )
      let other_dag = @strategy.captured_effect_run_dag(other)
      @strategy.stop_captured_dag(other_dag)
      assert_true(@strategy.retire_captured_task_outputs(other_dag))
      assert_true(
        client_effect_preconsumer_input_provenance(prepared, unit, run, 0)
        is Ok(_),
      )
    }
    let wire : @execution.RowWireLimits = {
      max_columns: 2,
      max_order_work: 10000,
      max_bytes: 20000,
      max_nodes: 10000,
      max_depth: 20,
    }
    let start_export = owner => {
      @strategy.start_captured_effect_local_unit_result_export(
        owner,
        0,
        {
          max_fields: 2,
          max_mapping_work: 1000,
          max_order_work: 10000,
          max_workspace_entries: 20,
        },
        10,
        execution.rows.input_values,
        wire,
        wire,
        { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
        1000,
      ).unwrap()
    }
    let exported = start_export(unit)
    let (stream, receipt) = combined_unit_finish_export(exported)
    let model_predecessors : Array[CombinedModelPredecessor] = []
    let retire_model_producer = () => {
      @execution.cancel_completed_output_export(stream)
      @execution.cancel_completed_relation_export_receipt(receipt)
      for index = model_predecessors.length() - 1; index >= 0; index = index - 1 {
        let original = model_predecessors[index]
        (original.operations.close)()
        // The Int32 fixture payload has no separate physical storage owner.
        original.payload_live.val = false
        let mut cursor = (original.operations.cleanup_local_continuation)()
        while !(original.operations.cleanup_refresh)() {
          let next = (original.operations.cleanup_local_continuation)()
          if next < 0L || next <= cursor {
            return false
          }
          cursor = next
        }
      }
      @strategy.retire_captured_task_outputs(dag)
    }
    if finished_result_loan {
      let dag = @strategy.captured_effect_run_dag(run)
      let graph = @strategy.captured_dag_graph(dag)
      let receiver = @strategy.next_captured_task(dag).unwrap()
      let edge = client_graph_unit_result_import_edge(graph, receiver, 0).unwrap()
      let data = @strategy.graph_data_at(graph, edge).unwrap()
      let input_slot = @strategy.data_edge_input(data)
      let port = @strategy_view.graph_result_input_port(graph, edge)
        .unwrap()
        .unwrap()
      assert_true(@results.port_order_term_count(port) > 0)
      let revoked = @strategy.borrow_captured_effect_acquired_unit_results(
        run,
        0,
        producer_pins,
        @strategy.checked_captured_effect_result_units(run, 65536, 64).unwrap(),
        1,
      ).unwrap()
      let independent_export = start_export(revoked)
      let (independent_stream, other_receipt) = combined_unit_finish_export(
        independent_export,
      )
      let unexpected_funding = Ref(false)
      let revoke_result = Ref(false)
      let readback = @execution.completed_relation_export_content
      assert_eq(
        @execution.output_stream_identity(readback(other_receipt)),
        @execution.output_stream_identity(readback(receipt)),
      )
      assert_true(
        @strategy.retain_captured_effect_local_unit_result_pending_input(
          exported,
          other_receipt,
          edge,
          10000,
          20000,
          _ => {
            unexpected_funding.val = true
            false
          },
        )
        is Err(ForeignOutput),
      )
      assert_true(
        @strategy.retain_captured_effect_local_unit_result_pending_input(
          independent_export,
          other_receipt,
          edge,
          10000,
          20000,
          _ => {
            revoke_result.val = @strategy.release_captured_effect_local_unit_inputs(
              revoked,
            )
            true
          },
        )
        is Err(ForeignOutput),
      )
      assert_false(
        @strategy.captured_next_task_has_prepared_input(dag, input_slot),
      )
      assert_false(unexpected_funding.val)
      assert_true(revoke_result.val)
      @execution.cancel_completed_relation_export_receipt(other_receipt)
      @execution.cancel_completed_output_export(independent_stream)
      let funded = Ref(0)
      let stage = (edge, fund) => {
        @strategy.retain_captured_effect_local_unit_result_pending_input(
          exported, receipt, edge, 10000, 20000, fund,
        )
      }
      let reentry_refused = Ref(false)
      let fund = _ => {
        funded.val += 1
        reentry_refused.val = stage(edge, _ => {
            funded.val += 100
            true
          })
          is Err(ForeignOutput)
        true
      }
      assert_true(stage(-1, fund) is Err(ForeignOutput))
      assert_eq(funded.val, 0)
      assert_true(
        stage(edge, _ => false) is Err(Export(Admission(CaptureLimit))),
      )
      assert_false(
        @strategy.captured_next_task_has_prepared_input(dag, input_slot),
      )
      stage(edge, fund).unwrap()
      stage(edge, fund).unwrap()
      assert_eq(funded.val, 1)
      assert_true(reentry_refused.val)
      let read = @strategy.captured_task_input(
        dag,
        receiver,
        10000,
        20000,
        input_index=input_slot,
        data_index=edge,
      ).unwrap()
      let lent = @execution.producer_read_original_output(read).unwrap()
      let upstream = @execution.completed_relation_export_original_source(
        receipt,
      ).unwrap()
      assert_false(physical_equal(lent, upstream))
      assert_eq(
        @execution.completed_row_count(lent),
        @execution.completed_row_count(upstream),
      )
      let receiver_interval = @strategy_view.graph_task_interval(
        graph, receiver,
      ).unwrap()
      let provenance = @strategy_view.checked_operand_provenance(
        graph,
        receiver,
        receiver_interval.first,
        0,
      ).unwrap()
      let borrow = @strategy.captured_effect_local_result_borrow(
        @strategy.captured_effect_local_unit_result_at(unit, 0).unwrap(),
      )
      let proves = view => {
        @strategy.captured_effect_local_unit_result_reaches_task(
          unit,
          borrow,
          provenance,
          edge,
          receiver,
          view,
          64,
          @strategy.graph_data_count(graph),
        )
      }
      assert_true(proves(lent))
      assert_false(proves(upstream))
      let independent = @execution.borrow_completed_result_export_input(
        @strategy.captured_effect_local_result_export_preparation(exported),
        receipt,
        upstream,
        () => true,
      ).unwrap()
      assert_false(proves(independent))
      @execution.cancel_completed_relation_export_receipt(receipt)
      assert_false(@execution.completed_output_available(lent))
      assert_true(@strategy.release_captured_effect_local_unit_inputs(unit))
      assert_false(proves(lent))
      assert_eq(
        @strategy.captured_completed_unit_result_count(producer_pins),
        1,
      )
      assert_true(
        @strategy.release_captured_completed_unit_results(producer_pins),
      )
      assert_false(
        @strategy.release_captured_completed_unit_results(producer_pins),
      )
      @strategy.stop_captured_dag(dag)
      assert_true(@strategy.retire_captured_task_outputs(dag))
      if child is Some(provider) {
        @local.cancel_managed_provider(provider) |> ignore
        assert_true(@local.cleanup_managed_provider(provider) is Ok(true))
      }
      return
    }
    let metadata_geometry = if artifact_geometry {
      Some(
        client_effect_source_unit_artifact_construction_geometry(
          combined, "out", receipt, admission, 100000, 10000, 100,
        ).unwrap(),
      )
    } else {
      None
    }
    let local_definition = issue_client_effect_local_result_definition(
      prepared, 0, "out", 100000, 10000, 100,
    ).unwrap()
    let artifact = if consumer_model || late_run_binding {
      issue_preconsumer_client_effect_unit_result_artifact(
        prepared, unit, exported, combined, local_definition, receipt, admission,
        definition, 100000, 10000, 100,
      ).unwrap()
    } else {
      issue_combined_source_client_effect_unit_result_artifact(
        prepared,
        unit,
        exported,
        combined,
        local_definition,
        receipt,
        admission,
        definition,
        publication.unwrap().source.invocation,
        publication.unwrap().source.observation,
        100000,
        10000,
        100,
      ).unwrap()
    }
    let manifest_geometry = if artifact_geometry {
      Some(
        client_effect_local_manifest_construction_geometry(
          combined.invocation,
          [artifact],
          100000,
          10000,
          100,
        ).unwrap(),
      )
    } else {
      None
    }
    let manifest = issue_client_effect_local_manifest(
      prepared,
      combined.invocation,
      [artifact],
      100000,
      10000,
      100,
    )
    assert_true(manifest is Ok(_))
    if metadata_geometry is Some(geometries) {
      let actual = [
        client_effect_local_result_definition_json(local_definition),
        client_effect_local_result_derivation_json(artifact),
        client_effect_local_result_ordering_json(artifact),
        client_effect_local_result_artifact_json(artifact),
      ]
      for index in 0..<geometries.length() {
        let (name, geometry) = geometries[index]
        let extra = if name == "local_result_definition" {
          0
        } else {
          let field = @publication.publication_contract_identity_field_for_name(
            name,
          ).unwrap()
          // These existing registered identities are ASCII SHA256 CIDs.
          @utf8.encode(
            "\"" +
            field +
            "\":\"" +
            @publication.publication_contract_identity(definition) +
            "\",",
          ).length()
        }
        assert_eq(@utf8.encode(actual[index]).length(), geometry.bytes + extra)
      }
      let mut max_nodes = 0
      let mut max_depth = 0
      let mut wire_units = 0L
      for index in 1..<geometries.length() {
        let (_, body) = geometries[index]
        // Each original seal adds exactly one scalar self-CID field.
        max_nodes = Int32::max(max_nodes, body.nodes + 1)
        max_depth = Int32::max(max_depth, body.depth)
        wire_units += actual[index].length().to_int64()
      }
      let retained = client_effect_local_result_artifact_retained_bytes(
        artifact, max_nodes, max_depth,
      ).unwrap()
      assert_true(retained > 2L * wire_units)
      assert_true(artifact.scope is Some(_))
      let without_scope = { ..artifact, scope: None, }
      assert_eq(
        retained -
        client_effect_local_result_artifact_retained_bytes(
          without_scope, max_nodes, max_depth,
        ).unwrap(),
        16L + 8L + 8L,
      )
      assert_true(
        client_effect_local_result_artifact_retained_bytes(
          artifact,
          max_nodes - 1,
          max_depth,
        )
        is None,
      )
      assert_true(
        physical_equal(
          client_effect_local_relation_export_receipt(artifact),
          receipt,
        ),
      )
      assert_eq(client_effect_local_result_artifact_json(artifact), actual[3])
      assert_eq(
        @utf8.encode(client_effect_local_manifest_json(manifest.unwrap())).length(),
        manifest_geometry.unwrap().bytes,
      )
    }
    assert_eq(
      client_effect_local_artifact_invocation_cid(artifact),
      combined.invocation.cid,
    )
    let mut retained_model_scope = None
    let mut retained_model_acquisition = None
    if two_result_ports {
      let dag = @strategy.captured_effect_run_dag(run)
      let receiver = @strategy.next_captured_task(dag).unwrap()
      let occurrence = infers[0].occurrence
      assert_true(receiver < occurrence.task)
      assert_eq(client_infer_occurrence_result_import_count(occurrence), 0)
      check_combined_unit_receiving_ports(
        dag,
        receiver,
        sequences[receiver],
        execution,
        measure,
      )
      let (direct, _) = read_saved_infer_scope_result_inputs(occurrence, None).unwrap()
      assert_true(direct.is_empty())
      let result_cid = client_effect_local_result_artifact_cid(artifact)
      let manifest_cid = client_effect_local_manifest_cid(manifest.unwrap())
      let encode_imports = (names : Array[String]) => {
        let imported = Json::array(
          names.map(name => {
            Json::object({
              "name": Json::string(name),
              "result_artifact_cid": Json::string(result_cid),
              "producer_local_manifest_cid": Json::string(manifest_cid),
            })
          }),
        )
        parse_plan_identity_value(imported.stringify(), 1000, 32, 8).unwrap()
      }
      // These are inherited imports. The decoder may admit both names; the
      // original port order is verified when the saved Scope borrows them.
      let reached = occurrence.input.provenance.result_imports()
      assert_eq(reached.length(), 2)
      // Operand traversal reaches the left side before the right side. Unit
      // declaration ordinals are independent of that order.
      assert_eq(
        reached
        .to_owned()
        .map(port => (port.ordinal, port.interface.input_name)),
        [(1, "rows"), (0, "other_rows")],
      )
      assert_not_eq(reached[0].receiver.input, reached[1].receiver.input)
      let names = Array::makei(reached.length(), index => {
        let import_port = reached[index]
        assert_eq(import_port.receiver.consumer, receiver)
        let edge = @strategy.graph_data_at(graph, import_port.edge_index).unwrap()
        assert_eq(@strategy.data_edge_input(edge), import_port.receiver.input)
        assert_eq(
          client_graph_unit_result_import_edge(
            graph,
            receiver,
            import_port.ordinal,
          ),
          Some(import_port.edge_index),
        )
        assert_eq(
          client_infer_occurrence_reached_result_import_at(
            occurrence,
            import_port.ordinal,
          ),
          Some((0, "out")),
        )
        assert_true(physical_equal(import_port.port, result_port))
        import_port.interface.input_name
      })
      assert_eq(names, ["rows", "other_rows"])
      let (stored, _) = read_saved_infer_scope_result_inputs(
        occurrence,
        Some(encode_imports(names)),
      ).unwrap()
      assert_eq(stored, names.map(name => (name, result_cid, manifest_cid)))
      for foreign in [[names[0], names[0]], [names[0], "foreign_rows"]] {
        assert_true(
          read_saved_infer_scope_result_inputs(
            occurrence,
            Some(encode_imports(foreign)),
          )
          is Err(ForeignInput),
        )
      }
    }
    let request_on_checked_input = model_boundary is ModelRequest ||
      (model_boundary is AfterModel && single_source)
    if model_boundary is BeforeModel || request_on_checked_input {
      let dag = @strategy.captured_effect_run_dag(run)
      let graph = @strategy.captured_dag_graph(dag)
      let occurrence = infers[0].occurrence
      let receiver = @strategy.next_captured_task(dag).unwrap()
      assert_true(receiver < occurrence.task)
      assert_eq(
        @strategy.graph_task_unit_index(graph, receiver),
        Some(occurrence.stage),
      )
      let edge = client_graph_unit_result_import_edge(graph, receiver, 0).unwrap()
      let port = @strategy_view.graph_result_input_port(graph, edge)
        .unwrap()
        .unwrap()
      guard artifact.source is ResultSource(original, _) else {
        fail("committed producer Result must own the pre-Model Artifact")
      }
      let result = @strategy.captured_any_result_borrow_occurrence(original)
      assert_true(
        physical_equal(@execution.managed_result_occurrence_port(result), port),
      )
      assert_true(
        client_graph_unit_result_import_edge(graph, occurrence.task, 0) is None,
      )
      assert_true(
        client_effect_local_manifest_matches(
          manifest.unwrap(),
          prepared,
          combined.invocation,
          [artifact],
        ),
      )
      assert_true(
        @strategy.captured_effect_local_unit_result_export_matches_receipt(
          unit, exported, receipt,
        ),
      )
      assert_true(
        client_effect_local_artifact_run_invocation_cid(artifact) is None,
      )
      assert_false(@strategy.captured_task_completed(dag, occurrence.task))
      if host_prefix_inputs {
        let data = @strategy.graph_data_at(graph, edge).unwrap()
        let receiving_slot = @strategy.data_edge_input(data)
        let original = @strategy.captured_task_input(
          dag,
          receiver,
          10000,
          20000,
          input_index=receiving_slot,
          data_index=edge,
        ).unwrap()
        let owner = @strategy.graph_task_owner(graph, receiver).unwrap()
        let sequence = sequences[receiver]
        let input_slots : Array[(Int32, Int32, @execution.ProducerRead)] = []
        for position in 0..<@execution.generated_sequence_step_count(sequence) {
          let step = @execution.generated_sequence_step_index_at(
            sequence, position,
          ).unwrap()
          let node = @lower.node_at(@lower.bound_preparation(owner), step).unwrap()
          for port in 0..<@lower.node_input_count(node) {
            if @strategy_view.graph_task_operation_receiving_slot(
                graph, receiver, owner, step, port,
              ) ==
              Some(receiving_slot) {
              input_slots.push((step, port, original))
            }
          }
        }
        assert_eq(captures.length(), 2)
        assert_eq(input_slots.length(), 1)
        assert_true(infers[0].keyed is None)
        assert_true(infers[0].direct_occurrences is None)
        let decisions = graph.bound_source_decisions().unwrap()
        assert_true(
          decisions.direct_entry(captures.length())
          is Err(ForeignDirectSourceReads),
        )
        let source_acquisitions = Array::makei(captures.length(), slot => {
          decisions.direct_entry(slot).unwrap().0
        })
        assert_false(
          client_composed_keyed_host_inputs_match(
            run,
            infers[0],
            receiver,
            ledger,
            source_acquisitions[:],
            captures,
            [WholeSourceOriginal(right.2), WholeSourceOriginal(left.2)],
            input_slots,
          ),
        )
        assert_true(
          client_composed_keyed_host_inputs_match(
            run,
            infers[0],
            receiver,
            ledger,
            source_acquisitions[:],
            captures,
            [WholeSourceOriginal(left.2), WholeSourceOriginal(right.2)],
            input_slots,
          ),
        )
        assert_false(
          client_composed_keyed_host_inputs_match(
            run,
            infers[0],
            receiver,
            ledger,
            source_acquisitions[:],
            [captures[1], captures[0]],
            [WholeSourceOriginal(left.2), WholeSourceOriginal(right.2)],
            input_slots,
          ),
        )
        let foreign = @resources.create_ledger({
          planning_work: 100000,
          attempts: 10,
          holdings: 10,
          transfer_bytes: 10000000L,
          retained_bytes: 10000000L,
          execution_bytes: 10000000L,
        }).unwrap()
        assert_false(
          client_composed_keyed_host_inputs_match(
            run,
            infers[0],
            receiver,
            foreign,
            source_acquisitions[:],
            captures,
            [WholeSourceOriginal(left.2), WholeSourceOriginal(right.2)],
            input_slots,
          ),
        )
        assert_false(
          client_composed_keyed_host_inputs_match(
            run,
            infers[0],
            receiver,
            ledger,
            source_acquisitions[:],
            captures,
            [WholeSourceOriginal(left.2), WholeSourceOriginal(right.2)],
            [],
          ),
        )
      }
      if request_on_checked_input {
        if direct_source {
          assert_true(
            @strategy.captured_any_result_borrow_cell_output(original) is None,
          )
          assert_false(
            @strategy.captured_any_result_borrow_requires_managed_export(
              original,
            ),
          )
        }
        let model_originals : Array[ClientInferSourceOriginal] = originals.map(value => {
          match value {
            QuerySourceOriginal(requirement) => Query(requirement)
            WholeSourceOriginal(acquisition) => Whole(acquisition)
          }
        })
        let ancestry = test_admit_client_infer_composed_sources_owned(
          occurrence, captures, identities, model_originals, logical, sources, authority,
          "2026-11-11T00:00:01.000Z", "2026-11-11T00:00:02.000Z",
        ).unwrap()
        assert_eq(
          ancestry.ports,
          Array::makei(model_originals.length(), index => (index, "rows")),
        )
        assert_eq(client_infer_occurrence_result_import_count(occurrence), 0)
        let data = @strategy.graph_data_at(graph, edge).unwrap()
        let receiving = @strategy.captured_task_input(
          dag,
          receiver,
          10000,
          20000,
          input_index=@strategy.data_edge_input(data),
          data_index=edge,
        ).unwrap()
        check_combined_unit_model_request(
          dag,
          infers[0],
          sequences,
          receiving,
          ancestry,
          allowed,
          definition,
          authority,
          (artifact, manifest.unwrap()),
          if model_columns {
            "1|7"
          } else {
            "later"
          },
          execution,
          measure,
          model_predecessors,
          model_boundary,
        )
      }
    }
    if model_boundary is AfterModel {
      assert_true(
        client_effect_local_artifact_run_invocation_cid(artifact) is None,
      )
      let occurrence = infers[0].occurrence
      let (model_input, _) = open_combined_unit_model_input(
        dag, occurrence, sequences, execution, measure, model_predecessors, model_boundary,
      )
      defer close_combined_unit_model_input(model_input) |> ignore
      let input = @local_query_time.client_infer_completed_input(model_input).unwrap()
      guard artifact.source is ResultSource(borrow, _) else {
        fail("original producer borrow")
      }
      if direct_source {
        assert_true(
          @strategy.captured_any_result_borrow_cell_output(borrow) is None,
        )
        assert_false(
          @strategy.captured_any_result_borrow_requires_managed_export(borrow),
        )
      }
      let original_output = @strategy.captured_any_result_borrow_export_original_output(
        borrow, receipt,
      ).unwrap()
      let imported = @local_query_time.client_infer_completed_result_artifact_input(
        model_input,
        occurrence,
        infers[0],
        0,
        artifact,
        manifest.unwrap(),
      ).unwrap()
      let verified = prepare_client_infer_retained_effect_result_artifact_input(
        occurrence,
        infers[0],
        input,
        0,
        artifact,
        manifest.unwrap(),
      ).unwrap()
      // The producer's Result and the consumer's import alias are distinct.
      assert_eq(
        client_infer_occurrence_reached_result_import_at(occurrence, 0),
        Some((0, "out")),
      )
      let first_alias = if two_result_ports { "other_rows" } else { "rows" }
      let binding = client_infer_result_artifact_input_binding(
        imported, occurrence, input,
      ).unwrap()
      assert_eq(
        binding,
        (first_alias, client_effect_local_result_artifact_cid(artifact)),
      )
      assert_eq(
        client_infer_result_artifact_input_binding(verified, occurrence, input).unwrap(),
        binding,
      )
      let second = @local_query_time.client_infer_completed_result_artifact_input(
        model_input,
        occurrence,
        infers[0],
        1,
        artifact,
        manifest.unwrap(),
      )
      let second_import = if two_result_ports {
        let second = second.unwrap()
        assert_eq(
          client_infer_occurrence_reached_result_import_at(occurrence, 1),
          Some((0, "out")),
        )
        let other_binding = client_infer_result_artifact_input_binding(
          second, occurrence, input,
        ).unwrap()
        assert_eq(
          other_binding,
          ("rows", client_effect_local_result_artifact_cid(artifact)),
        )
        assert_not_eq(binding.0, other_binding.0)
        Some(second)
      } else {
        assert_true(second is Err(ForeignInput))
        None
      }
      let model_receipt = combined_unit_model_input_receipt(
        input,
        execution.rows.input_values,
      )
      defer @execution.cancel_completed_relation_export_receipt(model_receipt)
      if direct_source {
        assert_true(
          @strategy.captured_any_result_borrow_export_original_output(
            borrow, model_receipt,
          )
          is None,
        )
      }
      let ancestry = if shared_ancestry {
        let value = test_admit_client_infer_composed_sources_owned(
          occurrence,
          captures,
          identities,
          [Whole(left.2), Whole(right.2)],
          logical,
          sources,
          authority,
          "2026-11-11T00:00:01.000Z",
          "2026-11-11T00:00:02.000Z",
        ).unwrap()
        assert_eq(value.inputs.length(), 2)
        assert_eq(value.ports.map(port => port.1), ["rows", "rows"])
        assert_true(
          test_admit_client_infer_composed_sources_owned(
            occurrence,
            [left.0, left.0],
            [left.1, left.1],
            [Whole(left.2), Whole(left.2)],
            [left.4, left.4],
            [left.3, left.3],
            authority,
            "2026-11-11T00:00:01.000Z",
            "2026-11-11T00:00:02.000Z",
          )
          is Err(ForeignInput),
        )
        // Even genuine ancestry cannot stand in for the actual joined Result.
        assert_true(
          issue_client_infer_occurrence_call_scope(
            occurrence,
            infers[0],
            input,
            model_receipt,
            100000,
            10000,
            100,
            sources=Some(value),
          )
          is Err(ForeignInput),
        )
        Some(value)
      } else {
        None
      }
      let scope = issue_client_infer_occurrence_call_scope(
        occurrence,
        infers[0],
        input,
        model_receipt,
        100000,
        10000,
        100,
        result_inputs=if second_import is Some(original) {
          [imported, original]
        } else {
          [imported]
        },
        sources=ancestry,
      ).unwrap()
      if single_source {
        let original_manifest = manifest.unwrap()
        assert_eq(original_manifest.artifacts.length(), 1)
        assert_true(physical_equal(original_manifest.artifacts[0], artifact))
        let compiled = client_effect_allowed_component_run(allowed, None)
        let observations = live_model_scope_imports(
          compiled,
          scope,
          100000,
          10000,
          100,
          None,
        ).unwrap()
        let (scopes, relations) = model_scope_relations(
          observations,
          100000,
          10000,
          100,
          None,
        ).unwrap()
        assert_eq(relations.length(), 1)
        assert_eq(scopes.length(), 1)
        assert_false(source_free_effect_result_scope_matches(scopes[0]))
        assert_eq(observations.length(), 1)
        assert_true(physical_equal(observations[0].input, imported))
        assert_eq(
          client_infer_result_artifact_original_cids(observations[0].input),
          (
            client_effect_local_result_artifact_cid(artifact),
            client_effect_local_manifest_cid(original_manifest),
          ),
        )
        assert_true(
          model_effect_imports_match(
            prepared,
            scope,
            occurrence,
            None,
            observations,
          ),
        )
        assert_true(@strategy.release_captured_effect_local_unit_inputs(unit))
        assert_eq(
          @strategy.captured_completed_unit_result_count(producer_pins),
          1,
        )
        assert_true(
          live_model_scope_imports(compiled, scope, 100000, 10000, 100, None)
          is Err(Invocation(IncompleteResultImports)),
        )
        assert_false(client_infer_call_scope_generation_available(scope))
        assert_true(
          @strategy.release_captured_completed_unit_results(producer_pins),
        )
        if direct_source {
          assert_true(
            @strategy.captured_any_result_borrow_export_original_output(
              borrow, receipt,
            )
            is None,
          )
        }
        if child is Some(provider) {
          @local.cancel_managed_provider(provider) |> ignore
          assert_true(@local.cleanup_managed_provider(provider) is Ok(true))
        }
        assert_true(close_combined_unit_model_input(model_input))
        @execution.cancel_completed_relation_export_receipt(model_receipt)
        assert_true(retire_model_producer())
        return
      }
      if second_import is Some(second) {
        let observed = issue_scope_model_result_import_observations(
          prepared, scope, 100000, 10000, 100,
        ).unwrap()
        assert_eq(observed.length(), 2)
        assert_true(
          model_effect_imports_match(
            prepared,
            scope,
            occurrence,
            None,
            observed,
          ),
        )
        let original = ClientEffectModelUnitMemberInput::{
          scope,
          sources: None,
          inputs: Captured(None),
        }
        let unit_imports = collect_model_unit_result_input_originals(
          [original, original],
          10000,
        ).unwrap()
        assert_eq(unit_imports.length(), 2)
        for index, port in unit_imports {
          assert_true(physical_equal(port, observed[index].input))
          assert_true(
            port.original is Effect(actual, producer) &&
            physical_equal(actual, artifact) &&
            physical_equal(producer, manifest.unwrap()),
          )
        }
        assert_false(
          same_effect_model_result_input_original(
            unit_imports[0],
            unit_imports[1],
          ),
        )
        // Both import names refer to the same producer. CIDs alone cannot
        // distinguish a swapped or repeated port on the restored Read.
        let snapshot = client_infer_call_scope_snapshot(scope).unwrap()
        let available = Ref(true)
        let saved = read_client_infer_saved_call_scope(
          client_effect_allowed_component_run(allowed, None),
          definition,
          occurrence,
          infers[0],
          snapshot,
          authority,
          () => available.val,
        ).unwrap()
        let ports = [0, 1].map(index => {
          restore_effect_result_artifact_input(
            saved,
            input,
            index,
            artifact,
            manifest.unwrap(),
          ).unwrap()
        })
        let restore = inputs => {
          restore_client_infer_call_scope(
            saved,
            input,
            model_receipt,
            sources=ancestry,
            result_inputs=inputs,
          )
        }
        assert_true(restore(ports.rev()) is Err(ForeignInput))
        assert_true(restore([ports[0], ports[0]]) is Err(ForeignInput))
        assert_true(restore([ports[0]]) is Err(ForeignInput))
        let restored = restore(ports).unwrap()
        assert_eq(client_infer_call_scope_snapshot(restored).unwrap(), snapshot)
        for index, port in ports {
          assert_true(physical_equal(restored.result_inputs[index], port))
        }
        available.val = false
        assert_true(restore(ports) is Err(ForeignInput))
        assert_false(client_infer_call_scope_generation_available(restored))
        // Both inputs were issued through the checked receiving Task
        // and its committed input evidence. Mutating the public view cannot replace the sealed originals.
        scope.result_inputs[1] = imported
        assert_false(client_infer_call_scope_generation_available(scope))
        assert_true(
          issue_scope_model_result_import_observations(
            prepared, scope, 100000, 10000, 100,
          )
          is Err(_),
        )
        assert_false(
          model_effect_imports_match(
            prepared,
            scope,
            occurrence,
            None,
            observed,
          ),
        )
        scope.result_inputs[1] = second
        assert_true(client_infer_call_scope_generation_available(scope))
        assert_false(
          model_effect_imports_match(prepared, scope, occurrence, None, [
            observed[0],
            observed[0],
          ]),
        )
        scope.result_inputs.clear()
        scope.result_inputs.push(imported)
        assert_false(client_infer_call_scope_generation_available(scope))
        assert_true(
          issue_scope_model_result_import_observations(
            prepared, scope, 100000, 10000, 100,
          )
          is Err(_),
        )
        scope.result_inputs.push(second)
        let replacement = prepare_client_infer_retained_effect_result_artifact_input(
          occurrence,
          infers[0],
          input,
          1,
          artifact,
          manifest.unwrap(),
        ).unwrap()
        assert_false(physical_equal(replacement, second))
        scope.result_inputs[1] = replacement
        assert_false(client_infer_call_scope_generation_available(scope))
        assert_true(
          issue_scope_model_result_import_observations(
            prepared, scope, 100000, 10000, 100,
          )
          is Err(_),
        )
        scope.result_inputs[1] = second
        let entered = Ref(0)
        assert_true(
          issue_scope_model_result_import_observations(
            prepared,
            scope,
            100000,
            10000,
            100,
            before_body=Some(fn(_, _, _) {
              entered.val += 1
              scope.result_inputs[1] = imported
              true
            }),
          )
          is Err(ForeignResultImport),
        )
        assert_eq(entered.val, 1)
        scope.result_inputs[1] = second
        assert_true(client_infer_call_scope_generation_available(scope))
        assert_true(
          model_effect_imports_match(
            prepared,
            scope,
            occurrence,
            None,
            issue_scope_model_result_import_observations(
              prepared, scope, 100000, 10000, 100,
            ).unwrap(),
          ),
        )
      }
      if model_scope_imports || model_scope_backing {
        let observations = issue_scope_model_result_import_observations(
          prepared, scope, 100000, 10000, 100,
        ).unwrap()
        assert_eq(observations.length(), 1)
        assert_true(physical_equal(observations[0].input, imported))
        assert_true(
          model_effect_imports_match(
            prepared,
            scope,
            occurrence,
            None,
            observations,
          ),
        )
        assert_false(
          model_effect_imports_match(prepared, scope, occurrence, None, []),
        )
        let sources = ancestry.unwrap()
        assert_eq(sources.inputs.length(), 2)
        for _, original in sources.inputs {
          assert_true(
            model_effect_scope_imported_source(observations, original),
          )
        }
        let input_source = sources.inputs[0]
        let (source, logical, started, completed) = @publication.model_source_observation_originals(
          input_source.observation,
        )
        let original_facts = match input_source.original {
          Whole(original) =>
            @planning.source_acquisition_evidence_facts(original)
          Query(original) =>
            @planning.query_requirement_source_evidence_facts(original)
        }
        let facts = original_facts.unwrap()
        let sibling_source = @publication.admit_model_source_observation(
          source,
          logical,
          facts.source_ref,
          facts.source_contract_cid,
          authority,
          facts.source_data_policy_cid,
          started,
          completed,
        ).unwrap()
        assert_false(physical_equal(input_source.observation, sibling_source))
        assert_true(
          same_effect_model_source_original(
            input_source.observation,
            sibling_source,
          ),
        )
        assert_false(
          same_effect_model_source_original(
            input_source.observation,
            sources.inputs[1].observation,
          ),
        )
        guard @json.parse(observations[0].wire) is Object(observed) else {
          fail("original import body")
        }
        assert_eq(observed["input_name"], Json::string("rows"))
        assert_eq(
          observed["result_artifact_cid"],
          Json::string(client_effect_local_result_artifact_cid(artifact)),
        )
        assert_eq(
          observed["producer_local_manifest_cid"],
          Json::string(client_effect_local_manifest_cid(manifest.unwrap())),
        )

        // Exercise the actual semantic Model closure with this genuine Scope.
        // The admitted body below is explicit test DATA, not a claim that a
        // Model ran or that physical construction/publication was funded.
        let (logical, schema) = @publication.model_input_artifact_relation_identities(
          scope.artifact,
        ).unwrap()
        let preimage = "{\"input_logical_relation_cid\":\"" +
          logical +
          "\",\"input_relation_schema_cid\":\"" +
          schema +
          "\",\"outcome_logical_relation_cid\":\"" +
          logical +
          "\",\"outcome_relation_schema_cid\":\"" +
          schema +
          "\",\"source_ordinal\":" +
          occurrence.step.to_string() +
          ",\"unit_definition_cid\":\"" +
          scope.unit_definition_cid +
          "\",\"version\":\"actql-local-model-observation/0.1\"}"
        let model_cid = "sha256:" + @sha.hex(@utf8.encode(preimage))
        let model = @publication.admit_local_effect_dependency_body(
          "local_model_observation",
          preimage.replace(
            old=",\"source_ordinal\":",
            new=",\"self_cid\":\"" + model_cid + "\",\"source_ordinal\":",
          ),
          100000,
          10000,
          100,
        ).unwrap()
        let acquired = issue_single_model_client_effect_acquired_evidence(
          client_effect_allowed_component_run(allowed, None),
          scope,
          model,
          sources,
          retention,
          100000,
          10000,
          100,
        ).unwrap()
        if model_scope_imports {
          assert_mixed_model_acquisition_relations(acquired)
          // Keep the actual Source ancestors and Model input, but omit the
          // checked Result port. Source originals do not satisfy a Result import.
          let without_result = {
            ..scope,
            result_inputs: [],
            original_result_inputs: [],
          }
          let compiled = client_effect_allowed_component_run(allowed, None)
          let original = prepare_client_effect_model_unit_observations(
            compiled,
            without_result,
            [(without_result, model)],
            10000,
          ).unwrap()
          assert_true(
            issue_effect_model_unit_acquisition(
              original,
              [
                {
                  scope: without_result,
                  sources: Some(sources),
                  inputs: Captured(None),
                },
              ],
              retention,
              100000,
              10000,
              100,
              None,
            )
            is Err(Invocation(IncompleteResultImports)),
          )
          // A saved producer must lend the very same checked Result before
          // the receiving Model exists. It cannot pin the final inventory.
          let snapshot = client_infer_call_scope_snapshot(scope).unwrap()
          let available = Ref(true)
          let saved = read_client_infer_saved_call_scope(
            compiled,
            definition,
            occurrence,
            infers[0],
            snapshot,
            authority,
            () => available.val,
          ).unwrap()
          let producer = manifest.unwrap()
          let port = restore_effect_result_artifact_input(
            saved, input, 0, artifact, producer,
          ).unwrap()
          let rebound = restore_client_infer_call_scope(
            saved,
            input,
            model_receipt,
            sources=ancestry,
            result_inputs=[port],
          ).unwrap()
          assert_true(physical_equal(rebound.result_inputs[0], port))
          // Restored ancestry is not a second live Source acquisition.
          for origin in [None, Some(saved)] {
            assert_true(
              issue_single_model_client_effect_acquired_evidence(
                compiled,
                rebound,
                model,
                sources,
                retention,
                100000,
                10000,
                100,
                saved_scope=origin,
              )
              is Err(Invocation(ForeignCapturedInput)),
            )
          }
          let unit = prepare_client_effect_model_unit_observations(
            compiled,
            rebound,
            [(rebound, model)],
            10000,
          ).unwrap()
          let bound = Ref(true)
          let offered_manifest = Ref(producer)
          let acquire = (
            count : Int32,
            fund : ((
              String,
              @encode.EncodingConstructionGeometry,
              ClientEffectDependencyKeySource,
            ) -> Bool)?,
          ) => {
            issue_effect_model_unit_acquisition(
              unit,
              [
                {
                  scope: rebound,
                  sources: None,
                  inputs: Bound(count, index => {
                    if index == 0 && bound.val {
                      Some((artifact, offered_manifest.val))
                    } else {
                      None
                    }
                  }),
                },
              ],
              retention,
              100000,
              10000,
              100,
              fund,
            )
          }
          assert_true(
            acquire(0, None) is Err(Invocation(IncompleteResultImports)),
          )
          let foreign_manifest = {
            ..producer,
            artifacts: producer.artifacts.copy(),
          }
          assert_eq(
            client_effect_local_manifest_cid(foreign_manifest),
            client_effect_local_manifest_cid(producer),
          )
          assert_false(physical_equal(foreign_manifest, producer))
          offered_manifest.val = foreign_manifest
          assert_true(acquire(1, None) is Err(Invocation(ForeignResultImport)))
          offered_manifest.val = producer
          assert_true(
            acquire(1, Some((_, _, _) => false)) is Err(Invocation(Encoding)),
          )
          let live = acquire(1, None).unwrap()
          let restored = live.for_scope(rebound).unwrap()
          let expired_during_construction = Ref(false)
          let refused_reentry = Ref(false)
          assert_true(
            acquire(
              1,
              Some((_, _, _) => {
                available.val = false
                expired_during_construction.val = true
                refused_reentry.val = live.for_scope(rebound) is None &&
                  acquire(1, None) is Err(Invocation(ForeignCapturedInput))
                true
              }),
            )
            is Err(Invocation(ForeignCapturedInput)),
          )
          assert_true(expired_during_construction.val)
          assert_true(refused_reentry.val)
          assert_true(live.for_scope(rebound) is None)
          available.val = true
          retained_model_acquisition = Some((live, rebound))
          assert_true(physical_equal(restored.call_scope, rebound))
          assert_true(
            client_effect_model_acquired_direct_sources(restored).is_empty(),
          )
          assert_eq(restored.unit.invocation.cid, acquired.unit.invocation.cid)
          assert_eq(
            restored.unit.scope_imports[0].wire,
            acquired.unit.scope_imports[0].wire,
          )
          assert_eq(
            @publication.publication_contract_identity(restored.unit.scope),
            @publication.publication_contract_identity(acquired.unit.scope),
          )
          assert_eq(
            client_infer_call_scope_snapshot(rebound).unwrap(),
            snapshot,
          )
          assert_true(
            acquire(
              1,
              Some((_, _, _) => {
                bound.val = false
                true
              }),
            )
            is Err(Invocation(ForeignResultImport)),
          )
          bound.val = true
          assert_true(acquire(1, None) is Ok(_))
        }
        assert_true(physical_equal(acquired.call_scope, scope))
        // Both ancestors belong to the imported Unit, not to this Model.
        assert_eq(sources.inputs.length(), 2)
        assert_true(
          client_effect_model_acquired_direct_sources(acquired).is_empty(),
        )
        assert_eq(acquired.unit.scope_imports.length(), 1)
        assert_true(
          physical_equal(acquired.unit.scope_imports[0].input, imported),
        )
        assert_eq(acquired.unit.import_relations.length(), 1)
        assert_eq(
          effect_model_acquired_relation_cids(acquired.unit).unwrap().length(),
          1,
        )
        assert_eq(
          @publication.publication_contract_identity(acquired.unit.scope),
          @publication.publication_contract_identity(artifact.scope.unwrap()),
        )
        guard @json.parse(
            client_effect_local_invocation_json(acquired.unit.invocation),
          )
          is Object(invocation) &&
          invocation["observation_cids"] is Array(cids) else {
          fail("original Model invocation")
        }
        assert_eq(cids.length(), 2)
        assert_true(cids.contains(Json::string(model_cid)))
        assert_true(cids.contains(Json::string(observations[0].cid)))
        let bodies = acquired.unit.scope_import_bodies()
        assert_eq(bodies.length(), 2)
        assert_eq(bodies[0].0, "result_import_observation")
        assert_eq(bodies[0].1, observations[0].cid)
        assert_eq(bodies[1].0, "acquisition_relation")
        if model_scope_backing {
          let kinds : Array[String] = []
          let valid_shapes = Ref(true)
          let backed = issue_single_model_client_effect_acquired_evidence(
            client_effect_allowed_component_run(allowed, None),
            scope,
            model,
            sources,
            retention,
            100000,
            10000,
            100,
            before_body=Some(fn(kind, shape, _) {
              valid_shapes.val = valid_shapes.val &&
                shape.bytes > 0 &&
                shape.nodes > 0
              kinds.push(kind)
              true
            }),
          ).unwrap()
          assert_eq(backed.unit.invocation.cid, acquired.unit.invocation.cid)
          assert_true(valid_shapes.val)
          assert_eq(
            @publication.publication_contract_identity(backed.unit.scope),
            @publication.publication_contract_identity(acquired.unit.scope),
          )
          assert_eq(kinds, [
            "result_import_observation", "acquisition_relation", "local_computation",
            "acquisition_scope",
          ])
          for position in 0..<kinds.length() {
            let entered = Ref(0)
            assert_true(
              issue_single_model_client_effect_acquired_evidence(
                client_effect_allowed_component_run(allowed, None),
                scope,
                model,
                sources,
                retention,
                100000,
                10000,
                100,
                before_body=Some(fn(_, _, _) {
                  let slot = entered.val
                  entered.val += 1
                  slot != position
                }),
              )
              is Err(_),
            )
            assert_eq(entered.val, position + 1)
            assert_true(client_infer_call_scope_generation_available(scope))
          }
        }
      }
      guard @json.parse(@publication.run_evidence_value_json(scope.effective))
        is Object(effective) &&
        effective["input_artifacts"] is Object(upstream) else {
        fail("original upstream effective inputs")
      }
      assert_eq(upstream.length(), if two_result_ports { 2 } else { 1 })
      assert_eq(
        upstream["rows"],
        Json::string(client_effect_local_result_artifact_cid(artifact)),
      )
      guard @json.parse(client_infer_call_scope_snapshot(scope).unwrap())
        is Object(snapshot) &&
        snapshot["result_inputs"] is Array(stored) else {
        fail("original upstream snapshot")
      }
      assert_eq(stored.length(), if two_result_ports { 2 } else { 1 })
      if shared_ancestry {
        guard snapshot["sources"] is Array(ancestors) else {
          fail("original Source ancestry")
        }
        assert_eq(ancestors.length(), 2)
      }
      if saved_artifact_scope {
        // The existing test ports supply authenticated historical custody;
        // this is not a Store, cold process, physical holding or Model grant.
        let original_snapshot = client_infer_call_scope_snapshot(scope).unwrap()
        let saved_available = Ref(true)
        let restored = match
          read_client_infer_saved_call_scope(
            client_effect_allowed_component_run(allowed, None),
            definition,
            occurrence,
            infers[0],
            original_snapshot,
            authority,
            () => saved_available.val,
          ) {
          Ok(value) => value
          Err(issue) => {
            let kind = match issue {
              ForeignOwner => "foreign_owner"
              ForeignInput => "foreign_input"
              UnsupportedBindings => "unsupported_bindings"
              KeyedAcquisition(_) => "keyed_acquisition"
              Encoding => "encoding"
              Evidence(_) => "evidence"
            }
            fail("OriginalArtifactSavedScope:" + kind)
          }
        }
        if !shared_ancestry {
          assert_true(restored.named_sources.is_empty())
          assert_eq(restored.result_inputs.length(), 1)
          let exhausted = select_client_direct_acquisition_occurrences(
            occurrence.owner,
            0,
          )
          assert_true(exhausted is Err(WorkLimit))
        }
        let port = restore_effect_result_artifact_input(
          restored,
          input,
          0,
          artifact,
          manifest.unwrap(),
        ).unwrap()
        check_restored_result_port_owner(
          restored, original_snapshot, authority, model_receipt, ancestry, imported,
          port,
        )
        let rebound = restore_client_infer_call_scope(
          restored,
          input,
          model_receipt,
          sources=ancestry,
          result_inputs=[port],
        ).unwrap()
        assert_true(
          restore_client_infer_call_scope(
            { ..restored, },
            input,
            model_receipt,
            sources=ancestry,
            result_inputs=[port],
          )
          is Err(ForeignInput),
        )
        assert_true(
          issue_client_infer_occurrence_call_scope(
            occurrence,
            infers[0],
            input,
            model_receipt,
            100000,
            10000,
            100,
            sources=ancestry,
            result_inputs=[port],
          )
          is Err(ForeignInput),
        )
        assert_true(physical_equal(rebound.result_inputs[0], port))
        assert_true(
          restore_client_infer_call_scope(
            restored,
            input,
            model_receipt,
            sources=ancestry,
          )
          is Err(ForeignInput),
        )
        if ancestry is Some(tuple) {
          assert_true(
            restore_client_infer_call_scope(restored, input, model_receipt, result_inputs=[
              port,
            ])
            is Err(ForeignInput),
          )
          assert_true(
            restore_client_infer_call_scope(
              restored,
              input,
              model_receipt,
              sources=Some(swap_infer_source_receipt_slots(tuple)),
              result_inputs=[port],
            )
            is Err(ForeignInput),
          )
          for index, source in tuple.inputs {
            assert_true(
              physical_equal(rebound.sources[index], source.observation),
            )
          }
        }
        assert_eq(
          @publication.run_evidence_value_identity(rebound.artifact),
          @publication.run_evidence_value_identity(scope.artifact),
        )
        assert_eq(
          @publication.run_evidence_value_identity(rebound.effective),
          @publication.run_evidence_value_identity(scope.effective),
        )
        assert_eq(
          client_infer_call_scope_snapshot(rebound).unwrap(),
          original_snapshot,
        )
        let retained_manifest = manifest.unwrap()
        let reader = prepare_client_infer_effect_result_reader(
          occurrence, 0, artifact, retained_manifest,
        ).unwrap()
        let matches_reader = (bound, saved, index) => {
          client_infer_call_scope_matches_effect_result_reader(
            bound, reader, index, artifact, retained_manifest, saved,
          )
        }
        assert_true(matches_reader(scope, None, 0))
        assert_true(matches_reader(rebound, Some(restored), 0))
        assert_false(matches_reader(scope, Some(restored), 0))
        assert_false(matches_reader(rebound, None, 0))
        assert_false(matches_reader(rebound, Some(restored), 1))
        assert_true(
          saved_model_retained_result_matches(
            rebound, restored, 0, artifact, retained_manifest,
          ),
        )
        assert_false(
          saved_model_retained_result_matches(
            scope, restored, 0, artifact, retained_manifest,
          ),
        )
        assert_false(
          saved_model_retained_result_matches(
            rebound, restored, 1, artifact, retained_manifest,
          ),
        )
        assert_true(
          client_infer_saved_effect_result_artifact_matches(
            restored,
            occurrence,
            infers[0],
            0,
            artifact,
            retained_manifest,
          ),
        )
        if saved_artifact_controls {
          let (name, artifact_cid, manifest_cid) = restored.result_inputs[0]
          let wrong_cid = "sha256:" + "0".repeat(64)
          for
            entry in [
              (name, wrong_cid, manifest_cid),
              (name, artifact_cid, wrong_cid),
            ] {
            let result_inputs = restored.result_inputs.copy()
            result_inputs[0] = entry
            let different = { ..restored, result_inputs, }
            assert_false(
              client_infer_saved_effect_result_artifact_matches(
                different,
                occurrence,
                infers[0],
                0,
                artifact,
                retained_manifest,
              ),
            )
            assert_true(
              restore_effect_result_artifact_input(
                different, input, 0, artifact, retained_manifest,
              )
              is Err(ForeignInput),
            )
            assert_true(
              restore_client_infer_call_scope(
                different,
                input,
                model_receipt,
                sources=ancestry,
                result_inputs=[port],
              )
              is Err(ForeignInput),
            )
            assert_false(matches_reader(rebound, Some(different), 0))
            assert_false(
              saved_model_retained_result_matches(
                rebound, different, 0, artifact, retained_manifest,
              ),
            )
          }
          let canonical = (value : Json) => {
            @canonical.stringify_value(
              @canonical.from_json(value, 100000, 100, 1000000),
              1000000,
              100000,
              100,
            )
          }
          for mode in 0..<7 {
            guard @json.parse(original_snapshot) is Object(changed) &&
              changed["result_inputs"] is Array(entries) &&
              entries[0] is Object(entry) else {
              fail("original Saved Artifact entry")
            }
            match mode {
              0 => changed["extra"] = Json::null()
              1 => entries.push(entries[0])
              2 => entry["name"] = Json::string("another-original-port")
              3 =>
                entry["result_artifact_cid"] = Json::string(
                  "sha256:" + "0".repeat(64),
                )
              4 =>
                entry["producer_local_manifest_cid"] = Json::string("invalid")
              5 => changed["result_inputs"] = Json::null()
              _ => changed["result_inputs"] = Json::array([])
            }
            assert_true(
              read_client_infer_saved_call_scope(
                client_effect_allowed_component_run(allowed, None),
                definition,
                occurrence,
                infers[0],
                canonical(Json::object(changed)),
                authority,
                () => true,
              )
              is Err(ForeignInput),
            )
          }
          saved_available.val = false
          assert_false(matches_reader(rebound, Some(restored), 0))
          assert_false(
            saved_model_retained_result_matches(
              rebound, restored, 0, artifact, retained_manifest,
            ),
          )
          assert_false(
            client_infer_saved_effect_result_artifact_matches(
              restored,
              occurrence,
              infers[0],
              0,
              artifact,
              retained_manifest,
            ),
          )
          assert_false(client_infer_call_scope_generation_available(rebound))
          assert_true(
            client_infer_call_scope_snapshot(rebound) is Err(ForeignInput),
          )
          assert_true(
            restore_client_infer_call_scope(
              restored,
              input,
              model_receipt,
              sources=ancestry,
              result_inputs=[port],
            )
            is Err(ForeignInput),
          )
          // Retiring the receiving historical borrow does not retire or
          // replace the independently held original producer/input Scope.
          assert_true(client_infer_call_scope_generation_available(scope))
        }
      }
      assert_true(client_infer_call_scope_generation_available(scope))
      retained_model_scope = Some(scope)
      assert_true(
        prepare_client_infer_retained_effect_result_artifact_input(
          occurrence,
          infers[0],
          original_output,
          0,
          artifact,
          manifest.unwrap(),
        )
        is Err(ForeignInput),
      )
      assert_true(close_combined_unit_model_input(model_input))
      assert_true(
        @local_query_time.client_infer_completed_result_artifact_input(
          model_input,
          occurrence,
          infers[0],
          0,
          artifact,
          manifest.unwrap(),
        )
        is Err(ForeignInput),
      )
    } else if model_boundary is NoModel {
      let final_inputs = @strategy.pin_captured_effect_sources(run, 10).unwrap()
      if late_run_binding || reuse_export {
        let cid = client_effect_local_result_artifact_cid(artifact)
        let artifact_wire = @publication.publication_contract_json(
          artifact.artifact,
        )
        assert_true(
          client_effect_local_artifact_run_invocation_cid(artifact) is None,
        )
        let original = publication.unwrap().source
        let materials : ClientEffectRunMaterials = {
          normalization: None,
          original_materials_cid: None,
          prepared,
          compilation,
          allowed,
          run_definition: definition,
          request: None,
        }
        assert_true(
          client_effect_combined_source_public_result_evidence_refs(
            materials,
            final_inputs,
            combined,
            artifact,
            0,
            original.invocation,
            original.observation,
          )
          is Err(ForeignInvocation),
        )
        // The final consumer can use the already selected Source-only Unit
        // context with the real final Run evidence. This independent issuer
        // checks semantic equality; the normal early Artifact is bound below.
        let final_artifact = issue_combined_source_client_effect_unit_result_artifact(
          prepared,
          unit,
          exported,
          combined,
          local_definition,
          receipt,
          admission,
          definition,
          original.invocation,
          original.observation,
          100000,
          10000,
          100,
        ).unwrap()
        assert_eq(client_effect_local_result_artifact_cid(final_artifact), cid)
        let foreign = issue_client_effect_run_definition(
          allowed, "combined-unit", "another-original-run", "2026-11-11T00:00:00.000Z",
          "2027-01-01T00:00:00.000Z",
        ).unwrap()
        assert_true(
          bind_client_effect_unit_artifact_run_context(
            prepared,
            final_inputs,
            artifact,
            admission,
            foreign,
            original.invocation,
            original.observation,
          )
          is Err(ForeignRun),
        )
        // Project the early Artifact the same way a final Effect does for an
        // imported producer, then project it again with the identical Run.
        for _ in 0..<2 {
          check_client_effect_imported_producer_run(
            prepared,
            final_inputs,
            artifact,
            admission,
            definition,
            original.invocation,
            original.observation,
          ).unwrap()
          assert_true(
            artifact.run_invocation is Some(bound) &&
            physical_equal(bound, original.invocation),
          )
        }
        assert_eq(cid, client_effect_local_result_artifact_cid(artifact))
        assert_eq(
          artifact_wire,
          @publication.publication_contract_json(artifact.artifact),
        )
        let (_, relations, scope, data_policy, _) = client_effect_combined_source_public_result_evidence_refs(
          materials,
          final_inputs,
          combined,
          artifact,
          0,
          original.invocation,
          original.observation,
        ).unwrap()
        assert_eq(
          relations,
          combined.relations.map(@publication.publication_contract_identity),
        )
        assert_eq(
          scope,
          @publication.publication_contract_identity(combined.scope),
        )
        assert_eq(data_policy, policy)
        assert_true(
          client_effect_combined_source_public_result_evidence_refs(
            materials,
            final_inputs,
            combined,
            artifact,
            1,
            original.invocation,
            original.observation,
          )
          is Err(ForeignDefinition),
        )
        assert_true(
          client_effect_combined_source_public_result_evidence_refs(
            materials,
            final_inputs,
            combined,
            artifact,
            0,
            foreign,
            original.observation,
          )
          is Err(ForeignInvocation),
        )
        if reuse_export {
          let original_receipt = artifact.export_receipt
          let physical = @strategy.start_captured_effect_local_result_export(
            final_inputs,
            0,
            {
              max_fields: 2,
              max_mapping_work: 1000,
              max_order_work: 10000,
              max_workspace_entries: 20,
            },
            10,
            execution.rows.input_values,
            wire,
            wire,
            { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
            1000,
          ).unwrap()
          let (physical_stream, physical_receipt) = combined_unit_finish_export(
            physical,
          )
          assert_false(physical_equal(original_receipt, physical_receipt))
          // The final export names the same checked port and has the same
          // bytes, but only the producer owns the receipt used by its Result.
          let limits = combined_unit_output_limits(
            execution.rows.input_values,
            wire,
          )
          let public = borrow_captured_effect_result_publication_export(
            run,
            final_inputs,
            0,
            exported,
            stream,
            receipt,
            limits,
            producer=Some(artifact),
          ).unwrap()
          assert_true(
            public.matches_captured_run(@strategy.captured_effect_run_dag(run)),
          )
          assert_true(
            public.receipt is Some(same) &&
            physical_equal(same, original_receipt),
          )
          assert_true(
            borrow_captured_effect_result_publication_export(
              run, final_inputs, 0, exported, stream, receipt, limits,
            )
            is Err(Output(ForeignMaterial)),
          )
          assert_true(
            borrow_captured_effect_result_publication_export(
              run,
              final_inputs,
              0,
              physical,
              physical_stream,
              physical_receipt,
              limits,
              producer=Some(artifact),
            )
            is Err(Output(ForeignMaterial)),
          )
          assert_true(
            borrow_captured_effect_result_publication_export(
              run,
              final_inputs,
              0,
              exported,
              physical_stream,
              receipt,
              limits,
              producer=Some(artifact),
            )
            is Err(Output(ForeignMaterial)),
          )
          assert_true(
            borrow_captured_effect_result_publication_export(
              run,
              final_inputs,
              0,
              exported,
              stream,
              receipt,
              { ..limits, max_rows: 0, },
              producer=Some(artifact),
            )
            is Err(Output(Admission(CaptureLimit))),
          )
          public.cancel()
          assert_true(
            @execution.completed_relation_export_receipt_live(receipt),
          )
          let snapshot = @execution.start_completed_relation_export_snapshot(
            stream, receipt, 20000, 10000, 20, 10000,
          ).unwrap()
          while !snapshot.advance(256).unwrap().0 {
            ()
          }
          let (rows, _) = snapshot.finish().unwrap()
          snapshot.cancel()
          let capture = admit_client_effect_unit_dependency_capture(
            materials, final_inputs, unit, artifact, 0, exported, receipt, rows,
            100000, 10000, 100,
          ).unwrap()
          assert_true(
            client_effect_dependency_capture_matches_artifact(capture, artifact),
          )
          assert_true(
            admit_client_effect_unit_dependency_capture(
              materials, final_inputs, unit, artifact, 0, exported, physical_receipt,
              rows, 100000, 10000, 100,
            )
            is Err(ForeignExport),
          )
          check_client_effect_unit_artifact_export(
            prepared, final_inputs, artifact, physical, physical_receipt,
          ).unwrap()
          assert_true(
            check_client_effect_unit_artifact_export(
              prepared, final_inputs, artifact, exported, receipt,
            )
            is Err(ForeignExport),
          )
          assert_true(physical_equal(artifact.export_receipt, original_receipt))
          assert_true(
            physical_equal(
              client_effect_unit_artifact_original_definition(artifact).unwrap(),
              local_definition,
            ),
          )
          assert_eq(client_effect_local_result_artifact_cid(artifact), cid)
          assert_eq(
            @publication.publication_contract_json(artifact.artifact),
            artifact_wire,
          )
          @execution.cancel_completed_relation_export_receipt(physical_receipt)
        }
        let copied = @publication.issue_run_invocation_from_originals(
          client_effect_compilation_template(compilation),
          original.observation,
          @publication.NoModelSlots,
          @publication.NoContentGenerations,
          100000,
          10000,
          100,
        ).unwrap()
        assert_eq(
          @publication.publication_contract_identity(copied),
          @publication.publication_contract_identity(original.invocation),
        )
        assert_false(physical_equal(copied, original.invocation))
        assert_true(
          check_client_effect_imported_producer_run(
            prepared,
            final_inputs,
            artifact,
            admission,
            definition,
            copied,
            original.observation,
          )
          is Err(ForeignInvocation),
        )
        assert_true(
          artifact.run_invocation is Some(bound) &&
          physical_equal(bound, original.invocation),
        )
      }
      assert_true(
        client_effect_local_artifact_matches_inputs(artifact, final_inputs),
      )
      assert_true(@strategy.release_captured_effect_inputs(final_inputs))
    }
    assert_true(
      @strategy.captured_effect_local_unit_result_export_retained(
        unit, exported,
      ),
    )
    if retained_model_scope is Some(scope) {
      assert_true(client_infer_call_scope_generation_available(scope))
    }
    if retained_model_acquisition is Some((acquired, original)) {
      assert_true(acquired.for_scope(original) is Some(_))
    }
    assert_true(@strategy.release_captured_effect_local_unit_inputs(unit))
    if retained_model_acquisition is Some((acquired, original)) {
      assert_true(acquired.for_scope(original) is None)
    }
    if retained_model_scope is Some(scope) {
      assert_false(client_infer_call_scope_generation_available(scope))
    }
    assert_eq(@strategy.captured_effect_local_unit_result_count(unit), 0)
    assert_false(
      @strategy.captured_effect_local_unit_inputs_match_unit(
        unit,
        prepared.graph,
        0,
      ),
    )
    assert_false(
      @strategy.captured_effect_local_unit_result_export_retained(
        unit, exported,
      ),
    )
    assert_false(
      client_effect_local_artifact_matches_computation(artifact, prepared),
    )
    assert_false(@strategy.release_captured_effect_local_unit_inputs(unit))
    assert_eq(@strategy.captured_completed_unit_result_count(producer_pins), 1)
    assert_true(
      @strategy.release_captured_completed_unit_results(producer_pins),
    )
    if child is Some(provider) {
      @local.cancel_managed_provider(provider) |> ignore
      assert_true(@local.cleanup_managed_provider(provider) is Ok(true))
    }
    if model_boundary is AfterModel || model_boundary is ModelRequest {
      assert_true(retire_model_producer())
    }
    return
  }

  let inputs = @strategy.pin_captured_effect_sources(run, 10).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 2,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let exported = @strategy.start_captured_effect_local_result_export(
    inputs,
    0,
    {
      max_fields: 2,
      max_mapping_work: 1000,
      max_order_work: 10000,
      max_workspace_entries: 20,
    },
    10,
    execution.rows.input_values,
    wire,
    wire,
    { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    1000,
  ).unwrap()
  let (stream, receipt) = combined_unit_finish_export(exported)
  let local_definition = issue_client_effect_local_result_definition(
    prepared, 0, "out", 100000, 10000, 100,
  ).unwrap()
  if foreign_controls {
    let foreign_definition = issue_client_effect_run_definition(
      allowed, "combined-unit", "foreign-combined-run", "2026-11-11T00:00:00.000Z",
      "2027-01-01T00:00:00.000Z",
    ).unwrap()
    assert_true(
      issue_combined_source_client_effect_local_result_artifact(
        prepared,
        inputs,
        exported,
        combined,
        local_definition,
        receipt,
        admission,
        foreign_definition,
        publication.unwrap().source.invocation,
        publication.unwrap().source.observation,
        100000,
        10000,
        100,
      )
      is Err(ForeignRun),
    )
    let other_export = @strategy.start_captured_effect_local_result_export(
      inputs,
      0,
      {
        max_fields: 2,
        max_mapping_work: 1000,
        max_order_work: 10000,
        max_workspace_entries: 20,
      },
      10,
      execution.rows.input_values,
      wire,
      wire,
      { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
      1000,
    ).unwrap()
    let (other_stream, other_receipt) = combined_unit_finish_export(
      other_export,
    )
    let limits = combined_unit_output_limits(execution.rows.input_values, wire)
    let public = borrow_captured_effect_result_publication_export(
      run, inputs, 0, exported, stream, receipt, limits,
    ).unwrap()
    assert_true(
      public.matches_captured_run(@strategy.captured_effect_run_dag(run)),
    )
    assert_eq(
      public.receipt.map(value => physical_equal(value, receipt)),
      Some(true),
    )
    assert_true(
      borrow_captured_effect_result_publication_export(
        run, inputs, 0, exported, other_stream, receipt, limits,
      )
      is Err(Output(ForeignMaterial)),
    )
    assert_true(
      borrow_captured_effect_result_publication_export(
        run,
        inputs,
        0,
        exported,
        stream,
        receipt,
        { ..limits, max_rows: 0, },
      )
      is Err(Output(Admission(CaptureLimit))),
    )
    public.cancel()
    assert_true(@execution.completed_relation_export_receipt_live(receipt))
    assert_true(
      @strategy.captured_effect_local_result_export_matches_receipt(
        inputs, exported, receipt,
      ),
    )
    assert_true(
      issue_combined_source_client_effect_local_result_artifact(
        prepared,
        inputs,
        exported,
        combined,
        local_definition,
        other_receipt,
        admission,
        definition,
        publication.unwrap().source.invocation,
        publication.unwrap().source.observation,
        100000,
        10000,
        100,
      )
      is Err(ForeignExport),
    )
  } else {
    let artifact = issue_combined_source_client_effect_local_result_artifact(
      prepared,
      inputs,
      exported,
      combined,
      local_definition,
      receipt,
      admission,
      definition,
      publication.unwrap().source.invocation,
      publication.unwrap().source.observation,
      100000,
      10000,
      100,
    ).unwrap()
    assert_eq(
      client_effect_local_artifact_invocation_cid(artifact),
      combined.invocation.cid,
    )
    right_live.val = false
    assert_true(
      issue_combined_source_client_effect_local_result_artifact(
        prepared,
        inputs,
        exported,
        combined,
        local_definition,
        receipt,
        admission,
        definition,
        publication.unwrap().source.invocation,
        publication.unwrap().source.observation,
        100000,
        10000,
        100,
      )
      is Err(ForeignOwner),
    )
  }
  @strategy.release_captured_effect_inputs(inputs) |> ignore
  if child is Some(provider) {
    @local.cancel_managed_provider(provider) |> ignore
    assert_true(@local.cleanup_managed_provider(provider) is Ok(true))
  }
}

///|
test "combined Source Unit keeps both original inputs and requires its actual completed producer" {
  combined_source_unit_completed_fixture()
}

///|
test "combined Source Unit refuses a foreign Run and another actual export receipt" {
  combined_source_unit_completed_fixture(foreign_controls=true)
}

///|
test "completed two-Source JOIN retains its original Unit Results before the consumer" {
  combined_source_unit_completed_fixture(early_unit=true)
}

///|
test "preconsumer evidence requires both original direct Source receipts" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    preconsumer_sources=true,
  )
}

///|
test "preconsumer evidence refuses the same checked Unit from another Run" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    preconsumer_other_run=true,
  )
}

///|
test "two-Source producer Artifact exists before its original later Model" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
  )
}

///|
test "preconsumer Artifact binds its final original Run once without reissuing its body" {
  combined_source_unit_completed_fixture(early_unit=true, late_run_binding=true)
}

///|
test "saved original Result input Scope preserves the authenticated Artifact snapshot" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    saved_artifact_scope=true,
  )
}

///|
test "Saved Artifact metadata rejects malformed bindings and retains original custody" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    saved_artifact_scope=true,
    saved_artifact_controls=true,
  )
}

///|
test "combined Source Unit publishes canonical Request bodies from original noncanonical fields" {
  combined_source_unit_completed_fixture(canonical_request=true)
}

///|
test "joined Result scope keeps two original Source ancestors with one Artifact through Saved restore" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    saved_artifact_scope=true,
    saved_artifact_controls=true,
    shared_ancestry=true,
  )
}

///|
test "joined original Result delivers both Source columns to actual Model request" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=ModelRequest,
  )
}

///|
test "Source Unit construction geometry precedes the original bodies without Source current callbacks" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
    construction_geometry=true,
  )
}

///|
test "Source Unit Catalog wire construction honors the original before-body backing refusal" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
    catalog_guard=true,
  )
}

///|
test "original Unit Result Definition Artifact and Manifest geometry match their existing issuers" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
    artifact_geometry=true,
  )
}

///|
test "Model Effect import matching retains both Source ancestors through the original Result Scope before final inputs" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    shared_ancestry=true,
    model_scope_imports=true,
  )
}

///|
test "Model Scope semantic body backing refuses before each actual original emitter boundary" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    shared_ancestry=true,
    model_scope_backing=true,
  )
}

///|
test "original Unit Artifact survives a separately checked final physical export without receipt or Definition reissue" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    late_run_binding=true,
    reuse_export=true,
  )
}

///|
test "original two Result ports refuse duplicate missing replacement and reentrant mutable Scope inputs" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    two_result_ports=true,
  )
}

///|
test "same Host keyed prefix borrows one actual joined Result with both original Source inputs" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
    host_prefix_inputs=true,
  )
}

///|
test "direct singleton Whole Source quotes and retains its original scope" {
  let (compilation, _, _, _, _) = bound_effect_source_fixture()
  let prepared = client_effect_compilation_owner(compilation)
  let authority = "sha256:" + "a".repeat(64)
  let allowed = issue_client_effect_allowed_run(
    compilation,
    authority,
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "whole-singleton", "whole-singleton-run", "2026-11-11T00:00:00.000Z",
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let occurrences = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(occurrences), 1)
  assert_eq(
    client_direct_acquisition_occurrence_at(occurrences, 0),
    Some((0, 0, 0)),
  )
  let live = Ref(true)
  let (captured, identity, acquire, observation, input) = combined_unit_whole_capture(
    prepared, live, 0,
  )
  let policy = prepared_client_effect_publication_data_policy_cid(prepared).unwrap()
  let original = prepare_client_effect_direct_sources_publication(
    prepared,
    compilation,
    client_effect_allowed_run_admission(allowed),
    definition,
    occurrences,
    [captured],
    [identity],
    [WholeSourceOriginal(acquire)],
    [observation],
    [input],
    authority,
    policy,
    "2026-11-11T00:00:01.000Z",
    "2026-11-11T00:00:02.000Z",
    100000,
    10000,
    100,
    retained_source_metadata=0L,
  ).unwrap()
  let retention = product_expiry_original_retention(product_test_originals())
  let geometry = client_effect_combined_source_unit_construction_geometry(
    original, 0, retention, 100000, 10000, 100,
  ).unwrap()
  assert_eq(geometry.filter(part => part.0 == "acquisition_scope").length(), 1)
  assert_eq(geometry.filter(part => part.0 == "request_values").length(), 1)
  let combined = prepare_client_effect_combined_source_unit(
    original, 0, retention, 100000, 10000, 100,
  ).unwrap()
  assert_eq(combined.contributions.length(), 1)
  assert_true(physical_equal(combined.scope, combined.contributions[0].scope))
  assert_true(
    client_effect_local_invocation_matches(combined.invocation, prepared, 0),
  )
  assert_true(
    prepare_client_effect_combined_source_unit(
      original, 1, retention, 100000, 10000, 100,
    )
    is Err(_),
  )
  assert_true(
    prepare_client_effect_source_unit(
      combined.original,
      0,
      retention,
      100000,
      10000,
      100,
    )
    is Err(Invocation(MissingCapturedInput)),
  )
  live.val = false
  assert_true(
    prepare_client_effect_combined_source_unit(
      original, 0, retention, 100000, 10000, 100,
    )
    is Err(Invocation(ForeignCapturedInput)),
  )
}

///|
test "a singleton Source Unit with one Model uses the same preconsumer scope and invocation" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    single_source=true,
  )
}

///|
test "a directly acquired Result uses its exact receipt and receiving read for Model input" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    direct_source=true,
  )
}

///|
test "Effect stages a completed ordered Result receipt as the exact pre-Model loan" {
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=AfterModel,
    direct_source=true,
    finished_result_loan=true,
  )
}

///|
test "Effect and pre-Model Whole inputs reuse the sealed listing Source and its reservation" {
  combined_source_unit_completed_fixture(listing_extent=true)
  combined_source_unit_completed_fixture(
    early_unit=true,
    model_boundary=BeforeModel,
    single_source=true,
    listing_extent=true,
  )
}

///|
test "a completed Source Unit borrows its checked receipts before a later Source opens" {
  let document =
    #|{"version":"actql/0.1","id":"scoped-source-unit","stages":[{"id":"early","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"from":"left_rows","steps":[{"join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"value":"left.id"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}}},{"id":"late","inputs":{"early_rows":{"result":{"stage":"early","result":"out"}},"late_rows":{"connector":"crm/main","resource":"r"}},"from":"early_rows","steps":[{"join":{"with":"late_rows","kind":"inner","on":[{"left":"value","right":"id"}],"max_output_rows":4,"select":{"value":"left.value"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"early":{"from":{"stage":"early","result":"out"}},"late":{"from":{"stage":"late","result":"out"}}}}
  let environment = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    client_standard_effect_computation_limits(),
  ).unwrap()
  let (allowed, definition) = combined_unit_model_compilation(prepared, false)
  let occurrences = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(occurrences), 3)
  let authority = "sha256:" + "a".repeat(64)
  let policy = prepared_client_effect_publication_data_policy_cid(prepared).unwrap()
  fn receipt(stage, input, current) {
    let (source, identity, original, evidence, logical) = combined_unit_whole_capture(
      prepared,
      current,
      input,
      stage~,
    )
    { source, identity, original: Whole(original), logical, evidence, }
  }
  let visited_slots = []
  fn admit(unit, receipts : Map[Int32, ClientInferSourceReceipt]) {
    prepare_client_effect_source_unit_receipts(
      prepared,
      allowed.compilation,
      client_effect_allowed_run_admission(allowed),
      definition,
      occurrences,
      client_source_unit_slots(occurrences, unit)[:],
      slot => {
        visited_slots.push(slot)
        receipts.get(slot)
      },
      authority,
      policy,
      100000,
      10000,
      100,
      retained_source_metadata=0L,
    )
  }
  let left_live = Ref(true)
  let left = receipt(0, 0, left_live)
  let right = receipt(0, 1, Ref(true))
  let early = admit(0, Map([(1, right), (0, left)])).unwrap().unwrap()
  assert_true(physical_equal(early.source.receipts[0], left))
  assert_true(physical_equal(early.source.receipts[1], right))
  assert_false(early.source.receipts.contains(2))
  assert_eq(visited_slots, [0, 1])
  assert_true(
    admit(0, Map([(0, left)]))
    is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
  )
  assert_true(
    admit(1, Map([(0, left), (1, right)]))
    is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
  )
  let (late_stage, late_input, _) = client_direct_acquisition_occurrence_at(
    occurrences, 2,
  ).unwrap()
  assert_eq(late_stage, 1)
  let late = receipt(late_stage, late_input, Ref(true))
  assert_true(
    admit(1, Map([(2, left)]))
    is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
  )
  visited_slots.clear()
  let supplied = admit(1, Map([(0, left), (1, right), (2, late)]))
    .unwrap()
    .unwrap()
  assert_eq(visited_slots, [2])
  assert_eq(supplied.source.receipts.length(), 1)
  assert_true(physical_equal(supplied.source.receipts[2], late))
  left_live.val = false
  assert_true(admit(0, Map([(0, left), (1, right)])) is Err(_))
  assert_true(admit(1, Map([(0, left), (1, right), (2, late)])) is Ok(Some(_)))
}
