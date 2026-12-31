///|
extern "js" fn split_keyed_query_contract(name : String) -> String =
  #|(name) => process.getBuiltinModule('node:fs').readFileSync(process.cwd() + '/spec/contracts/' + name, 'utf8')

///|
fn split_keyed_query_listing(
  prepared : PreparedClientEffectComputation,
  declaration : @row_host.RowDeclaration,
  ledger : @resources.Ledger,
  stage : Int32,
  rows_wire : String,
) -> (
  @row_host.RowRun,
  @row_host.RowSourceCapture,
  @query.CapturedInputSource,
  @row_host.RowCapturedInput,
  @row_host.RowAcquisition,
) raise {
  let fragment = Some(product_test_fragment_wire())
  let ordered = Some(compiler_registered_ordered_wire())
  guard @local_query_time.prepare_installed_sequence_contracts(
      compiler_registered_body_wire(),
      compiler_registered_values_wire(),
      fragment,
      ordered,
    )
    is Ok(contracts) else {
    fail("load installed sequence contracts")
  }
  let requirement = match
    @local_query_time.prepare_effect_local_query_requirement(
      prepared,
      stage,
      0,
      contracts,
      compiler_registered_values_wire(),
      fragment,
      ordered,
    ) {
    Ok(value) => value
    Err(Sequences) => fail("split Query sequences")
    Err(MissingStage) => fail("split Query stage")
    Err(Requirement(_)) => fail("split Query acquisition requirement")
  }
  guard @row_host.prepare_row_acquisition(
      declaration,
      requirement,
      split_keyed_query_contract("actql-query-acquisition.json"),
      split_keyed_query_contract("actql-query-process-evidence.json"),
      read_limits=None,
    )
    is Ok(selected) else {
    fail("bind split Query row declaration")
  }
  let run = match
    @row_host.start_accounted_row_acquisition(
      selected,
      "split-fixture-" + stage.to_string(),
      _ => true,
      ledger,
      1000000L,
      1000000L,
    ) {
    Ok(value) => value
    Err(Physical(issue)) =>
      fail("split listing capacity: " + @debug.to_string(issue))
    Err(_) => fail("split listing registration")
  }
  let issuer = @values.bind_reference_issuer(
    (_, wire) => wire == keyed_work_resource(),
    _ => true,
  )
  guard @row_host.begin_row_run_with_page_limits(
      run,
      { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 1, },
      1,
      reference_issuer=Some(issuer),
    )
    is Ok(_) else {
    fail("open checked listing page")
  }
  guard @row_host.borrow_row_run_responses(run, selected) is Ok(response) else {
    fail("borrow listing response")
  }
  assert_true(
    @row_host.bind_row_run_response_borrow_cleanup(response, () => true)
    is Ok(_),
  )
  let body = @utf8.encode(rows_wire)
  guard @row_host.charge_row_run_page(run, body) is Ok(charge) else {
    fail("charge listing page")
  }
  guard @row_host.accept_charged_row_run_page(run, charge, body) is Ok(1) else {
    fail("admit listing page")
  }
  guard @row_host.finish_row_run(run) is Ok(_) else {
    fail("finish listing page")
  }
  guard @row_host.begin_row_capture(run) is Ok(_) else {
    fail("open original listing projection")
  }
  let mut complete = false
  for _ in 0..<10000 {
    match @row_host.advance_row_capture(run, 256) {
      Ok((true, _)) => {
        complete = true
        break
      }
      Ok((false, _)) => ()
      Err(Physical(issue)) =>
        fail("advance listing: " + @debug.to_string(issue))
      Err(_) => fail("advance original listing projection")
    }
  }
  assert_true(complete)
  let capture = match @row_host.capture_row_run(run) {
    Ok(value) => value
    Err(Physical(issue)) =>
      fail("retain projected listing: " + @debug.to_string(issue))
    Err(_) => fail("seal projected listing")
  }
  guard @row_host.row_capture_source(capture) is Ok(source) &&
    @row_host.row_capture_input(capture) is Some(input) else {
    fail("borrow sealed listing")
  }
  (run, capture, source, input, selected)
}

///|
fn check_split_keyed_effect(
  named_result : Bool,
  writer_slice~ : Bool = false,
) -> Unit raise {
  let (prepared, keyed, declaration) = generic_file_effect_fixture(
    split=true,
    named_result~,
    writer_slice~,
  )
  let original_limits = run_materials_limits()
  let limits = if writer_slice {
    { ..original_limits, sequence: client_standard_values_sequence_limits(), }
  } else {
    original_limits
  }
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "split-scope", "split-original", "2026-11-15T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = bind_prepared_client_effect_run(
    prepared,
    client_effect_allowed_run_admission(allowed),
    definition,
  ).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "split",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let measured = measure_client_effect_generic_keyed_plan_construction(
    prepared,
    keyed,
    limits.sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let plan = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  let compiled = client_effect_allowed_keyed_run(allowed, plan, definition).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 128,
    holdings: 128,
    transfer_bytes: 4000000L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let control = @resources.reserve_capacity(ledger, 100000L, 100000L).unwrap()
  let inventory = @resources.begin_original_ledger_inventory(
    ledger, control, 64, 64, 0,
  ).unwrap()
  let parent = bind_client_effect_keyed_original(
    prepared, compilation, compiled, definition, request, plan, keyed, ledger, inventory,
  ).unwrap()
  let (_, task, _) = client_keyed_acquisition_coordinates(keyed).unwrap()
  let resource = keyed_work_resource()
  let first = split_keyed_query_listing(
    prepared,
    declaration,
    ledger,
    0,
    "[{\"path\":\"first.txt\",\"resource\":" +
    resource +
    ",\"version\":\"first\"}]",
  )
  let second = split_keyed_query_listing(
    prepared,
    declaration,
    ledger,
    1,
    "[{\"path\":\"second.txt\",\"resource\":" +
    resource +
    ",\"version\":\"second\"}]",
  )
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let captures = [first, second]
  let reads = Array::makei(client_direct_acquisition_occurrence_count(direct), index => {
    let (stage, _, _) = client_direct_acquisition_occurrence_at(direct, index).unwrap()
    let requirement = @row_host.row_acquisition_requirement(captures[stage].4)
    let sequence = @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    )
    let original = @query.query_sequence_requirement(sequence)
    let assessment = @planning.assess_checked_source_pushdown(
      QueryRoute(original),
      @query.query_sequence_owner(sequence),
      None,
      {
        work: 1000000,
        bindings: 100,
        name_bytes: 20000,
        expression: limits.sequence.expressions,
      },
    ).unwrap()
    @strategy_view.QueryRead(original, assessment)
  })
  let (graph, _) = bind_client_source_decisions(direct, reads[:], 1000000).unwrap()
  let host = @strategy.open_source_inputs_effect_run_dag(
    prepared_client_effect_run_graph(bound),
    graph,
    [first.2, second.2],
    ledger,
    deferred_source_keyed=Some(task),
  ).unwrap()
  guard @acquisition.keyed_join_left(keyed.binding.join)
    is @pipeline.Step(left_step) else {
    fail("original UNION ALL step")
  }
  let component = plan.component
  let full = @execution.prepare_generated_sequence(
    whole_source_capture_contracts(),
    component.original.fragments.left.sequence,
    [],
    [],
    10000,
    1000000,
  ).unwrap()
  let sequence = @execution.select_generated_sequence_range(full, 0, left_step).unwrap()
  let execution = string_try_number_execution_limits()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  // Install strategy search before the completed lookup advances the Run generation.
  let compute = if named_result {
    let (execute, _, row, _) = prepare_split_keyed_compute_host(
      prepared, host, execution, measurement, wire,
    )
    Some((execute, row))
  } else {
    None
  }
  let provider = @local.local_bounded_relation_provider(
    execution, measurement, sequence,
  ).unwrap()
  guard prepare_client_effect_keyed_prefix_inputs(
      parent,
      host,
      sequence,
      10000,
      20000,
      borrow_managed=None,
    )
    is Ok(inputs) else {
    fail("borrow original completed listing edges")
  }
  for (step, port, read) in inputs {
    assert_true(
      @execution.producer_read_matches_operation_input(
        read,
        keyed.owner,
        step,
        port,
      ),
      msg="exact append input binding",
    )
    assert_true(
      @execution.producer_read_has_cell_access(read),
      msg="original append input cell access",
    )
  }
  assert_eq(inputs.length(), 2, msg="two append operands")
  assert_eq(
    @execution.generated_sequence_step_count(sequence),
    1,
    msg="append sequence",
  )
  guard @local.managed_provider_capacity(provider, sequence) is Some(capacity) else {
    fail("quote split prefix")
  }
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      0L,
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => fail("reserve split prefix: " + @debug.to_string(issue))
  }
  let child = match
    @local.start_managed_provider_with_inputs_and_execution(
      provider,
      sequence,
      inputs.map(input => @local.managed_provider_relation_input(input.2)),
      execution.rows.max_rows,
      measurement.max_bytes,
      execution,
    ) {
    Ok(value) => value
    Err(Execution(InputSet)) => fail("UNION ALL provider InputSet")
    Err(Guard(_)) => fail("UNION ALL provider Guard")
    Err(InputUnavailable) => fail("UNION ALL provider InputUnavailable")
    Err(CommonInputRows) => fail("UNION ALL provider CommonInputRows")
    Err(CapacityContract) => fail("UNION ALL provider CapacityContract")
    Err(UnsupportedInputShape) =>
      fail("UNION ALL provider UnsupportedInputShape")
    Err(InvalidLimits) => fail("UNION ALL provider InvalidLimits")
    Err(Execution(_)) => fail("UNION ALL provider Execution")
    Err(_) => fail("start original UNION ALL provider")
  }
  let mut output = None
  let mut total_work = 0L
  for _ in 0..<10000 {
    match @local.advance_managed_provider(child, 31) {
      Ok(@local.Complete(value, work~, ..)) => {
        total_work += work
        output = Some(value)
        break
      }
      Ok(@local.Continue(work~, ..) | @local.Settling(_, work~, ..)) =>
        total_work += work
      _ => fail("original UNION ALL must complete")
    }
  }
  guard output is Some(completed) else { fail("UNION ALL did not finish") }
  guard @execution.retain_completed_segment_inputs(
      completed, sequence, inputs, 10000,
    )
    is Some(_) else {
    fail("UNION ALL response receipt")
  }
  guard prepare_client_effect_keyed_prefix_left(
      parent,
      host,
      [first.3, second.3],
      sequence,
      inputs,
      completed,
      reservation,
      total_work,
      10000,
      20000,
    )
    is Ok(left) else {
    fail("bind completed UNION ALL left")
  }
  assert_eq(client_keyed_left_read_rows(left), Some(2))
  guard left.source is None && left.composed is Some(composed) else {
    fail("original composed listing prefix")
  }
  assert_true(client_keyed_left_source_matches(left, first.2))
  assert_true(client_keyed_left_source_matches(left, second.2))
  assert_false(
    client_keyed_left_source_matches(
      { ..left, composed: Some({ ..composed, host: None, }), },
      first.2,
    ),
  )
  let lookup = match
    start_client_effect_keyed_prefix_lookup_input(
      parent, left, 1000000, 1000000, 100000,
    ) {
    Ok(value) => value
    Err(Assembly(reason)) => fail("start split Keyed lookup: " + reason)
    Err(ForeignLeft) => fail("start split Keyed lookup: ForeignLeft")
    Err(_) => fail("start split Keyed lookup")
  }
  assert_true(client_effect_keyed_lookup_matches_parent(lookup, parent, ledger))
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 20000,
    max_depth: 20,
    max_work: 100000,
  }
  let original_reads = [
    @row_host.row_capture_original_read(first.1),
    @row_host.row_capture_original_read(second.1),
  ]
  for index, entry in [first, second] {
    let (_, capture, source, _, acquisition) = entry
    let requirement = @row_host.row_acquisition_requirement(acquisition)
    let identity = @query.identify_captured_source_relation(
      source,
      1,
      values,
      wire,
      wire,
      { max_fields: 10, max_bytes: 20000, max_nodes: 10000, max_depth: 20, },
      20000,
      retain_body_bytes=20000,
    ).unwrap()
    let logical = issue_captured_source_input_logical(
      client_effect_program_view(prepared).graph,
      source,
      identity,
      requirement,
      task=index,
    ).unwrap()
    let observation = @row_host.issue_row_source_evidence(
      acquisition,
      capture,
      identity,
      logical,
      client_request_authority_scope_cid(request),
      @planning.query_requirement_source_evidence_facts(requirement).unwrap().source_data_policy_cid,
      "2026-11-15T00:00:01.000Z",
    ).unwrap()
    match
      prepare_client_effect_keyed_generic_source_metadata(
        parent,
        lookup,
        identity,
        logical,
        observation,
        generic_keyed_retention_fixture(),
        1000000,
        100000,
        100,
        index~,
        retained_source_metadata=0L,
      ) {
      Ok(_) => ()
      Err(Assembly(reason)) => fail("split Source metadata: " + reason)
      Err(_) => fail("split Source metadata")
    }
  }
  let content = keyed_completion_content()
  let reference_issuer = @values.bind_reference_issuer(
    (_, text) => text == resource || text == content,
    _ => true,
  )
  let children = []
  for
    row, (expected, version) in [
      ("first.txt", "first"),
      ("second.txt", "second"),
    ] {
    let selected = keyed_work_request(lookup, row)
    assert_eq(find_client_keyed_lookup_response(lookup, selected).unwrap(), -1)
    let locator = match
      start_client_composed_keyed_file_locator(
        lookup,
        selected,
        [first.2, second.2],
        original_reads,
      ) {
      Ok(value) => value
      Err(Assembly(reason)) => fail("open locator: " + reason)
      Err(_) => fail("open original locator")
    }
    let mut path = None
    for _ in 0..<10000 {
      match advance_client_keyed_file_locator(locator) {
        Ok(Some(value)) => {
          path = Some(value)
          break
        }
        Ok(None) => ()
        Err(Assembly(reason)) => fail("scan locator: " + reason)
        Err(_) => fail("scan original locator")
      }
    }
    assert_eq(path, Some(expected))
    let acquisition = @row_host.prepare_keyed_row_acquisition(
      keyed.owner,
      keyed.facts,
      selected.request,
      declaration,
      {
        page: { max_bytes: 4096, max_nodes: 1000, max_depth: 32, max_rows: 1, },
        retention: values,
        request: {
          max_work: 100000,
          max_pairs: 10,
          values: { max_nodes: 2000, max_depth: 32, max_text_bytes: 32768, },
        },
        wire,
      },
    ).unwrap()
    let child = @row_host.start_accounted_keyed_row_acquisition(
      acquisition,
      "split-response-" + row.to_string(),
      _ => true,
      ledger,
      8192L,
      4096L,
      _ => true,
    ).unwrap()
    children.push(child)
    @row_host.begin_keyed_row_run(
      child,
      reference_issuer=Some(reference_issuer),
    ).unwrap()
    let response = @utf8.encode(
      "[{\"content\":" +
      content +
      ",\"media_type\":\"application/pdf\",\"path\":\"" +
      expected +
      "\",\"resource\":" +
      resource +
      ",\"version\":\"" +
      version +
      "\"}]",
    )
    let bytes = response.length().to_int64()
    observe_client_keyed_request_attempt(selected, 0L, 0L).unwrap()
    observe_client_keyed_response(selected, bytes, bytes, 0L).unwrap()
    @row_host.begin_row_run_keyed_page(child, response).unwrap()
    while @row_host.advance_row_run_keyed_page(child, 31).unwrap()
          is @row_host.KeyedPageContinue(..) {
      ()
    }
    @row_host.finish_row_run(child).unwrap()
    let capture = @row_host.retain_keyed_row_run(child).unwrap()
    finish_client_keyed_request_io(selected, 0L).unwrap()
    begin_client_keyed_lookup_response(
      lookup,
      selected,
      @row_host.keyed_row_capture_read(capture).unwrap(),
      capture=Some(capture),
    ).unwrap()
    while !advance_client_keyed_lookup_input(lookup, 31).unwrap() {
      ()
    }
  }
  let read = match
    finish_client_effect_keyed_generic_publication_input(
      parent, lookup, "2026-11-15T00:00:02.000Z", 1000000, 100000, 100,
    ) {
    Ok(value) => value
    Err(Assembly(reason)) => fail("split Keyed completion: " + reason)
    Err(Dependency(Static(issue))) =>
      fail("split Keyed catalog: " + @debug.to_string(issue))
    Err(_) => fail("split Keyed completion")
  }
  assert_eq(@execution.supplied_relation_read_row_count(read), 2)
  let dag = @strategy.captured_effect_run_dag(host)
  let (acquisition, _, decisions) = bound_client_keyed_source_port(
    keyed,
    @strategy.captured_dag_graph(dag),
  ).unwrap()
  let foreign = decisions.lookup_left_acquisitions(acquisition).unwrap()[0]
  assert_true(
    @strategy.complete_captured_supplied_input(dag, foreign, read) is Err(_),
  )
  @strategy.complete_captured_supplied_input(dag, acquisition, read).unwrap()
  assert_true(
    @strategy.complete_captured_supplied_input(dag, acquisition, read) is Err(_),
  )
  assert_true(client_effect_keyed_source_host_matches(parent, lookup, host))
  if compute is Some((execute, row_limits)) {
    check_split_keyed_result_and_writer(
      prepared,
      compilation,
      host,
      execute(),
      execution,
      row_limits,
      wire,
      writer_slice,
    )
  } else {
    let joined = @execution.prepare_generated_sequence(
      whole_source_capture_contracts(),
      component.original.fragments.joined.sequence,
      [],
      [],
      10000,
      1000000,
    ).unwrap()
    let (join, original_left, original_right) = prepare_client_keyed_lookup_join_inputs(
      lookup, joined,
    ).unwrap()
    let join_provider = @local.local_bounded_relation_provider(
      execution, measurement, join,
    ).unwrap()
    let join_child = @local.start_managed_provider_with_inputs_and_execution(
      join_provider,
      join,
      [
        @local.managed_provider_relation_input(original_left),
        @local.managed_provider_supplied_relation_input(original_right),
      ],
      execution.rows.max_rows,
      measurement.max_bytes,
      execution,
    ).unwrap()
    let paths = []
    for _ in 0..<10000 {
      match @local.advance_managed_provider(join_child, 31).unwrap() {
        @local.Continue(..) | @local.Settling(_, ..) => ()
        @local.Complete(output, ..) => {
          let storage = @execution.prepare_producer_storage(
            output, 10000, 20000,
          ).unwrap()
          let schema = @execution.producer_storage_schema(storage)
          let mut path = None
          for column in 0..<@schema.field_count(schema) {
            if @schema.field_at(schema, column).map(
                @schema.field_reference_name,
              ) ==
              Some("path") {
              path = Some(column)
              break
            }
          }
          for row in 0..<@execution.producer_storage_row_count(storage) {
            guard @execution.producer_storage_cell(storage, row, path.unwrap())
              is Some(@execution.Text(value)) else {
              fail("read original joined path")
            }
            paths.push(value)
          }
          break
        }
        _ => fail("original JOIN did not complete")
      }
    }
    assert_eq(paths, ["first.txt", "second.txt"])
    assert_true(@local.cleanup_managed_provider(join_child).unwrap())
  }
  let run = @strategy.captured_effect_run_dag(host)
  @strategy.stop_captured_dag(run)
  assert_true(@strategy.retire_captured_task_consumers(run))
  stop_client_keyed_lookup_input(lookup)
  for child in children {
    @row_host.close_accounted_row_run(child).unwrap()
  }
  let mut retired = false
  for _ in 0..<10000 {
    if cleanup_client_keyed_lookup_input(lookup, 256).unwrap() {
      retired = true
      break
    }
  }
  assert_true(retired)
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  @resources.settle_reservation(ledger, reservation).unwrap()
  @row_host.close_accounted_row_run(first.0).unwrap()
  @row_host.close_accounted_row_run(second.0).unwrap()
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
}

///|
fn prepare_split_keyed_compute_host(
  prepared : PreparedClientEffectComputation,
  captured : @strategy.CapturedEffectRunDAG,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  wire : @execution.RowWireLimits,
) -> (
  () -> Result[
    @local_query_time.LocalValuesExecution,
    @local_query_time.LocalValuesExecutionFailure,
  ],
  () -> Result[
    @local_query_time.LocalValuesTaskExecutionScope[
      @local_query_time.LocalValuesExecution,
    ],
    @local_query_time.LocalValuesExecutionFailure,
  ],
  @execution.RetainedRowDecodeLimits,
  Array[@execution.GeneratedSequence],
) {
  let run = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(run)
  let values = compiler_registered_values_wire()
  let fragment = Some(product_test_fragment_wire())
  let ordered = Some(compiler_registered_ordered_wire())
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    compiler_registered_body_wire(),
    values,
    fragment,
    ordered,
  ).unwrap()
  let sequences = @local_query_time.prepare_client_effect_local_sequences(
    prepared, contracts, values, fragment, ordered,
  ).unwrap()
  let compute = sequences[@strategy.graph_captured_prefix(graph):].to_owned()
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: limits.rows.max_rows,
    max_value_bytes: 20000,
    common_fragment: None,
  }
  let input = @local.local_default_import_limits(limits, measurement)
  let output : @local.LocalExportLimits = {
    max_rows: input.max_rows,
    values: input.values,
    wire,
    max_batch_bytes: input.max_batch_bytes,
  }
  let (registry, dispatch) = @local_query_time.prepare_local_compute_dispatch(
    graph,
    compute,
    limits,
    measurement,
    capacity,
    10000,
    inputs=Some((input, Some(0L))),
    output=Some((output, Some(0L))),
  ).unwrap()
  let host = @local_query_time.bind_local_compute_host(
    run,
    dispatch,
    registry,
    capacity,
    10000,
    20000,
    @local_query_time.local_compute_rates(1L, 100, 1000000),
    Some(@strategy.SearchLimits::from_planning_work(1000000)),
    issue => {
      match issue {
        Execution(original) => original
        _ => @strategy.RunIssue::ForeignCandidate
      }
    },
    issue => {
      match issue {
        Dispatch(Execution(original)) => original
        _ => @strategy.RunIssue::ForeignCandidate
      }
    },
    captured_effect=Some(captured),
  ).unwrap()
  let execute = () => {
    @local_query_time.execute_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      () => true,
    )
  }
  let open_scope = () => {
    @local_query_time.open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      () => true,
    )
  }
  (execute, open_scope, input.row, sequences)
}

///|
fn check_split_keyed_result_and_writer(
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  captured : @strategy.CapturedEffectRunDAG,
  completed : Result[
    @local_query_time.LocalValuesExecution,
    @local_query_time.LocalValuesExecutionFailure,
  ],
  limits : @execution.SequenceExecutionLimits,
  row_limits : @execution.RetainedRowDecodeLimits,
  wire : @execution.RowWireLimits,
  writer_slice : Bool,
) -> Unit raise {
  let run = @strategy.captured_effect_run_dag(captured)
  let execution = match completed {
    Ok(value) => value
    Err(failure) => {
      let task = @local_query_time.local_values_execution_failure_task(failure)
      match @local_query_time.local_values_execution_failure_issue(failure) {
        Driver(issue) =>
          fail(
            "split task " +
            task.unwrap_or(-1).to_string() +
            ": " +
            @local_driver.local_managed_failure_cause(issue).unwrap_or(
              "unknown",
            ),
          )
        _ => fail("split task execution")
      }
    }
  }
  let result_limits = combined_unit_output_limits(
    limits.rows.input_values,
    wire,
  )
  let selection = client_effect_compilation_result_transformation(
      compilation, prepared, 0,
    )
    .unwrap()
    .unwrap()
  assert_eq(client_result_transformation_task(selection), 2)
  assert_true(
    start_captured_client_result_transformation(
      selection, run, 1, result_limits,
    )
    is Err(ForeignSelection),
  )
  assert_true(
    execution.prepare_captured_result_export(run, 0, row_limits, 10000, 20000, {
      ..result_limits,
      max_rows: 1,
    })
    is Err(Bridge(Admission(CaptureLimit))),
  )
  let named = execution
    .prepare_captured_result_export(
      run, 0, row_limits, 10000, 20000, result_limits,
    )
    .unwrap()
  let exported = named.output_export()
  assert_true(exported.matches_captured_run(run))
  let rows = StringBuilder()
  while exported.next().unwrap() is Some(chunk) {
    rows.write_string(chunk)
  }
  rows.write_string(exported.finish().unwrap())
  let expected = "[{\"path\":\"first.txt\"},{\"path\":\"second.txt\"}]"
  assert_eq(rows.to_string(), expected)
  assert_eq(
    exported.content_identity().unwrap().0,
    "sha256:" + @sha.text_hex(expected).unwrap(),
  )
  named.close()
  let pins = @strategy.pin_captured_effect_sources(captured, 16).unwrap()
  assert_eq(@strategy.captured_effect_inputs_count(pins), 1)
  let writer = @strategy.captured_effect_input_at(pins, 0).unwrap()
  assert_eq(
    @strategy.captured_effect_input_task(writer),
    if writer_slice {
      6
    } else {
      3
    },
  )
  let index = for
    index in 0..<@strategy.captured_effect_local_result_count(pins) {
    if @strategy.captured_effect_local_result_matches_member(pins, index, 0) {
      break index
    }
  } nobreak {
    fail("the Writer's private Result is pinned")
  }
  let private_result = execution
    .prepare_effect_result_export(
      captured, pins, index, row_limits, 10000, 20000, result_limits,
    )
    .unwrap()
  let held = private_result.captured_export().unwrap()
  let pending = @strategy.captured_effect_local_result_export_preparation(held)
  while !@execution.advance_completed_result_relation_export(pending, 256).unwrap().0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    pending,
  ).unwrap()
  let writer_plan = @strategy.prepare_captured_effect_proposal_plan(
    pins, 0, 10, 10000,
  ).unwrap()
  let proposed = []
  while @execution.next_completed_output_export_canonical_row(
          stream, 100, 20, 1000,
        ).unwrap()
        is Some((row, _, value)) {
    proposed.push(
      @strategy.project_captured_effect_proposal_row(
        writer_plan, value, row, 10, 10000, 4096, 1000, 20,
      ).unwrap().1,
    )
  }
  let first = "{\"state\":\"present\",\"value\":{\"Name\":1}}"
  let second = "{\"state\":\"present\",\"value\":{\"Name\":2}}"
  let expected_writes = if writer_slice { [second] } else { [first, second] }
  assert_eq(proposed, expected_writes)
  @strategy.finish_captured_effect_proposal_plan(
    writer_plan,
    expected_writes.length(),
  ).unwrap()
  private_result.close()
  assert_true(@strategy.release_captured_effect_inputs(pins))
  assert_true(execution.close())
}

///|
test "split keyed Effect reads both original listings through UNION ALL and resolves their own paths" {
  check_split_keyed_effect(false)
}

///|
test "split keyed Effect publishes the original JOIN Result and retains one Writer input" {
  check_split_keyed_effect(true)
}

///|
test "split keyed Effect keeps the original Named Result before Writer WHERE ORDER BY and LIMIT" {
  check_split_keyed_effect(true, writer_slice=true)
}

///|
async test "split keyed Effect borrows two original managed Whole listings" {
  check_split_whole_keyed_predecessors(SameDAG)
}

///|
async test "split keyed Effect uses the restored first listing and the live second listing in plan order" {
  check_split_whole_keyed_predecessors(SameDAG, restore_first=true)
}

///|
async test "split keyed Effect reports missing output without its managed predecessor borrow" {
  check_split_whole_keyed_predecessors(NoBorrow)
}

///|
async test "split keyed Effect refuses a managed predecessor from another output slot" {
  check_split_whole_keyed_predecessors(ForeignProducer)
}

///|
priv enum SplitKeyedPredecessorBorrow {
  SameDAG
  NoBorrow
  ForeignProducer
}

///|
async fn check_split_whole_keyed_predecessors(
  selection : SplitKeyedPredecessorBorrow,
  restore_first~ : Bool = false,
) -> Unit {
  let (prepared, keyed, declaration) = generic_file_effect_fixture(
    split=true,
    split_whole=true,
    named_result=true,
  )
  let limits = run_materials_limits()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "split-scope", "split-original", "2026-11-15T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = bind_prepared_client_effect_run(
    prepared,
    client_effect_allowed_run_admission(allowed),
    definition,
  ).unwrap()
  let checked = prepared_client_effect_run_graph(bound)
  let graph = @strategy.checked_effect_run_graph(checked)
  let identity = @checked.source_identity(@strategy.graph_program(graph))
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 128,
    holdings: 128,
    transfer_bytes: 4000000L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let measured = measure_client_effect_generic_keyed_plan_construction(
    prepared,
    keyed,
    limits.sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let plan = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  let compiled = client_effect_allowed_keyed_run(allowed, plan, definition).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "split-whole",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let control = @resources.reserve_capacity(ledger, 100000L, 100000L).unwrap()
  let inventory = @resources.begin_original_ledger_inventory(
    ledger, control, 64, 64, 0,
  ).unwrap()
  let parent = bind_client_effect_keyed_original(
    prepared, compilation, compiled, definition, request, plan, keyed, ledger, inventory,
  ).unwrap()
  let originals = []
  let captures = []
  let captured_inputs = []
  let runs = []
  let mut receiving = None
  let page : @row_host.RowPageLimits = {
    max_bytes: 20000,
    max_nodes: 1000,
    max_depth: 20,
    max_rows: 3,
  }
  for stage, label in ["first", "second"] {
    let requests = @context.program_identity_stage_requests(identity, stage).unwrap()
    let original = match
      @acquisition.select_source_acquisition_route(requests, 0, 1000000) {
      Ok(WholeInputRoute(value)) => value
      Ok(QueryRoute(_)) =>
        fail("select-only listing at stage \{stage} routed to Query")
      Err(SourceInput(issue)) =>
        fail(
          "select-only listing at stage \{stage}: " + @debug.to_string(issue),
        )
      Err(QueryShape(_)) =>
        fail("select-only listing at stage \{stage} has an invalid Query shape")
    }
    let sequence = @lower.prepare_sequence(
      @strategy.graph_task_owner(graph, stage).unwrap(),
      limits.sequence,
    ).unwrap()
    let input = @row_host.prepare_row_input_acquisition(
      original,
      identity,
      sequence,
      whole_source_capture_contracts(),
      declaration,
      {
        max_rows: 3,
        page,
        retention: {
          max_nodes: 10000,
          max_text_bytes: 20000,
          max_depth: 20,
          max_work: 1000000,
        },
        wire: {
          max_columns: 7,
          max_order_work: 10000,
          max_bytes: 20000,
          max_nodes: 10000,
          max_depth: 20,
        },
      },
    ).unwrap()
    let run = @row_host.start_accounted_row_input_acquisition(
      input,
      None,
      "whole-listing-" + label,
      _ => true,
      ledger,
      20000L,
      20000L,
    ).unwrap()
    let resource = keyed_work_resource()
    let issuer = @values.bind_reference_issuer((_, wire) => wire == resource, _ => {
      true
    })
    @row_host.begin_row_run_with_page_limits(
      run,
      page,
      1,
      reference_issuer=Some(issuer),
    ).unwrap()
    let response = @row_host.borrow_row_input_run_responses(run, input).unwrap()
    @row_host.bind_row_run_response_borrow_cleanup(response, () => true).unwrap()
    let body = @utf8.encode(
      "[{\"path\":\"" +
      label +
      ".txt\",\"resource\":" +
      resource +
      ",\"version\":\"" +
      label +
      "\"}]",
    )
    let charge = @row_host.charge_row_run_page(run, body).unwrap()
    assert_eq(
      @row_host.accept_charged_row_run_page(run, charge, body).unwrap(),
      1,
    )
    @row_host.finish_row_run(run).unwrap()
    @row_host.begin_row_capture(run).unwrap()
    for _ in 0..<10000 {
      if @row_host.advance_row_capture(run, 256).unwrap().0 {
        break
      }
    }
    let capture = @row_host.capture_row_run(run).unwrap()
    if restore_first && stage == 0 {
      let read = @row_host.row_capture_original_read(capture).unwrap()
      let exported = @row_host.export_row_input_original_read(input, read).unwrap()
      let (schema, rows_cid, rows) = @row_host.row_original_capture_export_facts(
        exported,
      )
      @row_host.close_accounted_row_run(run).unwrap()
      assert_false(@execution.supplied_relation_read_available(read))
      let reservation = @resources.reserve_attempt(
        ledger,
        0L,
        20000L,
        20000L,
        quantities=@resources.quantity_neutral_amounts(ledger),
      ).unwrap()
      let holding = @resources.retain_allocation(ledger, reservation, 20000L).unwrap()
      let live = Ref(true)
      let (restored, source) = @row_host.restore_row_input_capture(
        input,
        schema,
        rows_cid,
        rows,
        () => live.val && @resources.holding_available(ledger, holding),
        reference_issuer=issuer,
      ).unwrap()
      @resources.settle_reservation(ledger, reservation).unwrap()
      let captured = @row_host.restored_row_capture_input(
        input, restored, source, ledger, reservation, holding, live,
      ).unwrap()
      assert_true(
        @row_host.row_captured_input_original_read(captured) is Some(_),
      )
      originals.push(original)
      captures.push(source)
      captured_inputs.push(captured)
      receiving = Some((restored, holding, live))
      continue
    }
    let source = @row_host.row_capture_source(capture).unwrap()
    assert_true(
      @query.captured_source_matches_input_acquisition(source, original),
    )
    originals.push(original)
    captures.push(source)
    captured_inputs.push(@row_host.row_capture_input(capture).unwrap())
    runs.push(run)
  }
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let reads : Array[@strategy_view.PlannedSourceRead] = []
  for index in 0..<client_direct_acquisition_occurrence_count(direct) {
    let (stage, _, task) = client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    let original = originals[stage]
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let assessment = @planning.assess_checked_source_pushdown(
      WholeInputRoute(original),
      owner,
      None,
      {
        work: 1000000,
        bindings: 100,
        name_bytes: 20000,
        expression: limits.sequence.expressions,
      },
    ).unwrap()
    reads.push(OriginalRead(original, assessment))
  }
  let (physical, _) = bind_client_source_decisions(direct, reads[:], 1000000).unwrap()
  let (_, task, _) = client_keyed_acquisition_coordinates(keyed).unwrap()
  assert_true(
    @strategy.open_source_inputs_effect_run_dag(
      checked,
      physical,
      captures,
      ledger,
      deferred_source_keyed=Some(0),
    )
    is Err(ForeignCapture),
  )
  assert_true(
    @strategy.open_source_inputs_effect_run_dag(
      checked,
      physical,
      [captures[0], captures[0]],
      ledger,
      deferred_source_keyed=Some(task),
    )
    is Err(ForeignCapture),
  )
  let host = @strategy.open_source_inputs_effect_run_dag(
    checked,
    physical,
    captures,
    ledger,
    deferred_source_keyed=Some(task),
  ).unwrap()
  let dag = @strategy.captured_effect_run_dag(host)
  let (lookup, _, decisions) = bound_client_keyed_source_port(
    keyed,
    @strategy.captured_dag_graph(dag),
  ).unwrap()
  let left = decisions.lookup_left_acquisitions(lookup).unwrap()
  assert_eq(
    left
    .iter()
    .map(index => decisions.at(index).unwrap().direct_read_index())
    .collect(),
    [Some(0), Some(1)],
  )
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  assert_true(!@strategy.captured_task_completed(dag, 0))
  assert_true(!@strategy.captured_task_completed(dag, 1))
  for stage, source in captures {
    let read = @query.captured_source_original_input_read(source).unwrap()
    assert_true(@strategy.source_input_dag_matches_read_at(dag, read, stage))
    assert_true(
      !@strategy.source_input_dag_matches_read_at(dag, read, 1 - stage),
    )
  }
  let execution = string_try_number_execution_limits()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let (_, open_scope, _, sequences) = prepare_split_keyed_compute_host(
    prepared, host, execution, measurement, wire,
  )
  let scope = open_scope().unwrap()
  assert_true(
    @local_query_time.drive_effect_sources_before_keyed(
      scope,
      task,
      () => true,
      () => true,
      (_, action) => {
        action()
        true
      },
    )
    is Ok(_),
  )
  assert_true(@strategy.captured_task_completed(dag, 0))
  assert_true(@strategy.captured_task_completed(dag, 1))
  assert_eq(@strategy.next_captured_task(dag), Some(task))
  for producer, source in captures {
    assert_false(
      @strategy.captured_source_input_original_matches(dag, producer, 0, source),
    )
    assert_true(
      @strategy.captured_source_input_original_matches(
        dag,
        producer,
        0,
        source,
        after_completion=true,
      ),
    )
    assert_false(
      @strategy.captured_source_input_original_matches(
        dag,
        producer,
        0,
        captures[1 - producer],
        after_completion=true,
      ),
    )
  }
  let borrower = scope.borrow_effect_predecessors(host).unwrap()
  guard @acquisition.keyed_join_left(keyed.binding.join) is @pipeline.Step(left) else {
    fail("original UNION ALL step")
  }
  let sequence = @execution.select_generated_sequence_range(
    sequences[task],
    0,
    left,
  ).unwrap()
  let inputs = prepare_client_effect_keyed_prefix_inputs(
    parent,
    host,
    sequence,
    execution.rows.operation_entries,
    measurement.max_bytes,
    borrow_managed=match selection {
      SameDAG => Some(borrower)
      NoBorrow => None
      ForeignProducer => Some(producer => borrower(1 - producer))
    },
  )
  match selection {
    NoBorrow => {
      assert_true(inputs is Err(ForeignLeft))
      assert_true(
        @strategy.captured_dag_failure(dag) is Some((_, MissingOutput)),
      )
    }
    ForeignProducer => {
      assert_true(inputs is Err(ForeignLeft))
      assert_true(
        @strategy.captured_dag_failure(dag) is Some((_, ForeignCandidate)),
      )
    }
    SameDAG => {
      let reads = inputs.unwrap()
      assert_eq(reads.length(), 2)
      assert_false(@strategy.captured_task_completed(dag, task))
      for (step, port, read) in reads {
        assert_true(
          @strategy.captured_keyed_prefix_input_matches(
            @strategy.captured_effect_run_dag(host),
            task,
            step,
            port,
            read,
          ),
        )
        assert_eq(@execution.producer_read_row_count(read), 1)
      }
      let schema = @execution.producer_read_schema(reads[0].2)
      let path = for column in 0..<@schema.field_count(schema) {
        if @schema.field_reference_name_at(schema, column) == Some("path") {
          break Some(column)
        }
      } nobreak {
        None
      }
      let path = path.unwrap()
      let provider = @local.local_bounded_relation_provider(
        execution, measurement, sequence,
      ).unwrap()
      let capacity = @local.managed_provider_capacity(provider, sequence).unwrap()
      let reservation = @resources.reserve_attempt(
        ledger,
        0L,
        @execution.execution_capacity_retained_bytes(capacity),
        @execution.execution_capacity_execution_bytes(capacity),
        quantities=@resources.quantity_neutral_amounts(ledger),
      ).unwrap()
      let child = @local.start_managed_provider_with_inputs_and_execution(
        provider,
        sequence,
        reads.map(input => @local.managed_provider_relation_input(input.2)),
        execution.rows.max_rows,
        measurement.max_bytes,
        execution,
      ).unwrap()
      let mut completed = None
      let mut total_work = 0L
      for _ in 0..<10000 {
        match @local.advance_managed_provider(child, 31) {
          Ok(@local.Complete(output, work~, ..)) => {
            total_work += work
            completed = Some(output)
            break
          }
          Ok(@local.Continue(work~, ..) | @local.Settling(_, work~, ..)) =>
            total_work += work
          _ => fail("original managed UNION ALL must complete")
        }
      }
      let output = completed.unwrap()
      assert_eq(@execution.completed_row_count(output), 2)
      assert_true(
        @execution.completed_cell(output, 0, path) is Some(Text("first.txt")),
      )
      assert_true(
        @execution.completed_cell(output, 1, path) is Some(Text("second.txt")),
      )
      let left = prepare_client_effect_keyed_prefix_left(
        parent,
        host,
        captured_inputs,
        sequence,
        reads,
        output,
        reservation,
        total_work,
        execution.rows.operation_entries,
        measurement.max_bytes,
      ).unwrap()
      assert_eq(client_keyed_left_read_rows(left), Some(2))
      assert_true(@local.cleanup_managed_provider(child).unwrap())
      @resources.settle_reservation(ledger, reservation).unwrap()
    }
  }
  assert_true(@local_query_time.close_retained_effect_task_scope(scope))
  for run in runs {
    @row_host.close_accounted_row_run(run).unwrap()
  }
  if receiving is Some((restored, holding, live)) {
    live.val = false
    assert_true(
      @row_host.row_captured_input_original_read(captured_inputs[0]) is None,
    )
    assert_true(@row_host.close_restored_row_original_input(restored, 64))
    @resources.release_allocation(ledger, holding).unwrap()
  }
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}
