///|
fn test_select_installed_source_input(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  stage : Int32,
  ordinal : Int32,
) -> @sourceviews.SourceAcquisitionRoute raise ClientRequestProgramPlanIssue {
  guard installed_source_request_matches(prepared, request) else {
    raise Preparation(ForeignOriginal)
  }
  test_select_checked_installed_source_input(prepared, stage, ordinal, 1000000)
}

///|
fn test_select_checked_installed_source_input(
  prepared : @publication_host.PreparedClientProgram,
  stage : Int32,
  ordinal : Int32,
  max_work : Int32,
) -> @sourceviews.SourceAcquisitionRoute raise ClientRequestProgramPlanIssue {
  let direct = match
    installed_direct_occurrences_owned(Pure(prepared), max_work~) {
    Ok(value) => value
    Err(issue) => raise Installed(issue)
  }
  for
    index in 0..<@publication_host.client_direct_acquisition_occurrence_count(
      direct,
    ) {
    if @publication_host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((owner, input, _)) &&
      owner == stage &&
      input == ordinal {
      return select_request_source_input_at(
        prepared,
        direct,
        index,
        CheckedRoute,
        None,
        _ => (),
      )
    }
  }
  raise Preparation(ForeignOriginal)
}

///|
// Capture order is the original shared Ledger's acquisition order. The
// checked receiving slots, not these array positions, select each input.
fn borrow_serialization_whole_captures(
  captures : Array[@row_source_host.RowSourceCapture],
  ledger : @resources.Ledger,
  max_work : Int32,
) -> @row_source_host.RowCapturedInputs? {
  if max_work < 0 || captures.is_empty() || captures.length() > max_work / 2 {
    return None
  }
  let originals = []
  for capture in captures {
    guard @row_source_host.row_capture_input(capture) is Some(original) &&
      @row_source_host.row_captured_input_source_original(original) is Some(_) else {
      return None
    }
    originals.push(original)
  }
  @row_source_host.borrow_row_captured_input_originals(
    originals, ledger, max_work,
  )
}

///|
// Use the original supplied reads of Whole Source captures. Neither a
// Query/Keyed capture nor an earlier external Compute Step can stand in for
// a checked pipeline input. Internal edges continue through the same provider.
fn prepare_whole_serialization_prefix_inputs(
  prepared : @publication_host.PreparedClientProgram,
  sequence : @execution.GeneratedSequence,
  captures : @row_source_host.RowCapturedInputs,
  ledger : @resources.Ledger,
  occurrence~ : Int32? = None,
) -> Result[Array[@local.ManagedProviderInput], ClientSerializationPrefixIssue] {
  let owner = @execution.generated_sequence_owner(sequence)
  let lower = @lower.bound_preparation(owner)
  let program = @checked.source_identity(
    @strategy.graph_program(@publication_host.prepared_client_graph(prepared)),
  )
  let slots : Array[Int32] = []
  let inputs : Array[@local.ManagedProviderInput] = []
  let count = @row_source_host.row_captured_inputs_count(captures)
  if occurrence is Some(index) && (index < 0 || index >= count) {
    return Err(Unavailable)
  }
  for index in 0..<count {
    if occurrence is Some(selected) && index != selected {
      continue
    }
    guard @row_source_host.row_captured_inputs_source_original_at(
        captures, index,
      )
      is Some(original) &&
      @sourceviews.source_acquisition_input(original) is @pipeline.Input(slot) &&
      !slots.contains(slot) &&
      @row_source_host.row_captured_inputs_source_at(captures, index)
      is Some(source) &&
      @query.captured_source_matches(source, program, owner) &&
      @query.captured_source_original_input_read(source) is Some(read) &&
      @execution.supplied_relation_read_matches_input(read, owner, slot) else {
      return Err(Unavailable)
    }
    slots.push(slot)
    inputs.push(@local.managed_provider_supplied_relation_input(read))
  }
  let mut used = 0
  let observed = Array::make(slots.length(), false)
  for index in 0..<@execution.generated_sequence_step_count(sequence) {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @lower.node_at(lower, step) is Some(node) else {
      return Err(Unavailable)
    }
    for port in 0..<@lower.node_input_count(node) {
      match @lower.node_input_target(node, port) {
        Some(@pipeline.Input(slot)) => {
          guard slots.search(slot) is Some(position) else {
            return Err(Unavailable)
          }
          if !observed[position] {
            observed[position] = true
            used += 1
          }
        }
        Some(target) if serialization_prefix_internal_input(
            sequence, step, target,
          ) => ()
        _ => return Err(Unavailable)
      }
    }
  }
  guard used == slots.length() &&
    used > 0 &&
    @row_source_host.row_captured_inputs_borrowed_available(captures, ledger) else {
    return Err(Unavailable)
  }
  Ok(inputs)
}

///|
test "terminal Content uses the actual completed Whole producer across checked stages" {
  let prepared = set_output_expression_prepared(
    text="FROM records |> SELECT id |> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'ids.jsonl', max_rows = 10, max_bytes = 1024) |> RESULT file",
    format=@frontend.Text,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("one checked terminal serialization")
  }
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    10,
    1024,
    10000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let direct = @publication_host.select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let (stage, ordinal, _) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  let original = @publication_host.prepare_client_source_acquisition(
    prepared, stage, ordinal,
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let source = prepare_installed_catalog_whole_source_capacity(
    prepared,
    original,
    contracts,
    "duckdb",
    installed_row_input_policy(100, 4096, 4096, 2, 5000),
  ).unwrap()
  // Actual Row and prefix children share the same live original census.
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 2,
    holdings: 1,
    transfer_bytes: 4096L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 65536L, 65536L).unwrap()
  @resources.begin_original_ledger_inventory(ledger, bootstrap, 3, 1, 0).unwrap()
  |> ignore
  let run = @row_source_host.start_accounted_row_input_acquisition(
    source.acquisition,
    source.provider,
    "whole-serialize-capture",
    _ => true,
    ledger,
    4096L,
    4096L,
  ).unwrap()
  let limits = @row_source_host.row_input_acquisition_limits(source.acquisition)
  @row_source_host.begin_row_run_with_page_limits(
    run,
    limits.page,
    limits.max_rows,
  ).unwrap()
  let wire = @utf8.encode("[{\"id\":2,\"amount\":20},{\"id\":1,\"amount\":10}]")
  let charge = @row_source_host.charge_row_run_page(run, wire).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(run, charge, wire).unwrap(),
    2,
  )
  @row_source_host.finish_row_run(run).unwrap()
  @row_source_host.begin_row_capture(run).unwrap()
  let mut captured = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
      captured = true
      break
    }
  }
  assert_true(captured)
  let capture = @row_source_host.capture_row_run(run).unwrap()
  assert_true(
    borrow_serialization_whole_captures([capture, capture], ledger, 1000)
    is None,
  )
  let originals = borrow_serialization_whole_captures([capture], ledger, 1000).unwrap()
  let (_, execution, measurement) = client_local_execution_limits()
  let (sequence, provider, capacity) = serialization_prefix_provider(
    prepared,
    task,
    step,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    execution,
    measurement,
    whole=true,
  ).unwrap()
  let bindings = @publication_host.prepared_client_serialization_upstream_inputs(
    prepared, task, step, 1, 100000,
  ).unwrap()
  guard bindings is [input] else { fail("the original Whole input") }
  let edge = input.receiver
  let upstream = prepare_terminal_serialization_upstream(
    prepared,
    task,
    edge.producer,
    (edge.source_input.unwrap(), edge.target),
    contracts,
  ).unwrap()
  let inputs = prepare_whole_serialization_prefix_inputs(
    prepared,
    upstream.sequence,
    originals,
    ledger,
    occurrence=Some(0),
  ).unwrap()
  let (priced, capacity) = price_terminal_serialization_upstreams(
    [upstream],
    [inputs],
    capacity,
    execution,
    measurement,
  ).unwrap()
  let bounded = priced[0].execution
  assert_eq(bounded.rows.max_rows, 2)
  assert_true(
    bounded.rows.input_values.max_nodes < execution.rows.input_values.max_nodes,
  )
  assert_true(
    bounded.rows.output_values.max_nodes <
    execution.rows.output_values.max_nodes,
  )
  assert_eq(
    bounded.rows.input_values.max_text_bytes,
    execution.rows.input_values.max_text_bytes,
  )
  assert_eq(
    bounded.rows.output_values.max_text_bytes,
    execution.rows.output_values.max_text_bytes,
  )
  assert_eq(bounded.max_work, execution.max_work)
  let reservation = @resources.reserve_attempt(
    ledger,
    0L,
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_execution_bytes(capacity),
    quantities=@resources.quantity_neutral_amounts(ledger),
  ).unwrap()
  let prefix = serialization_prefix_reservation(ledger, reservation)
  start_retained_serialization_upstream(
    prefix,
    priced,
    sequence,
    provider,
    [inputs],
    execution,
    measurement,
  ).unwrap()
  let mut completed = None
  for _ in 0..<10000 {
    match advance_client_serialization_prefix(prefix, 256).unwrap() {
      @local.Complete(output, ..) => {
        completed = Some(output)
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("the original Whole prefix did not complete")
    }
  }
  let encoder = @publication_host.start_client_serialization_encoder(
    component.barrier,
    max_rows=10,
    max_bytes=1024,
    max_value_nodes=1000,
    max_value_depth=100,
    max_frames=100,
  ).unwrap()
  let input = @publication_host.bind_client_serialization_input_read(
    component.barrier,
    @execution.prepare_serialization_input_read(
      component.barrier,
      completed.unwrap(),
    ).unwrap(),
    encoder,
    None,
  ).unwrap()
  assert_eq(@publication_host.client_serialization_input_rows(input), 2)
  assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
  @row_source_host.close_accounted_row_run(run).unwrap()
  assert_true(
    borrow_serialization_whole_captures([capture], ledger, 1000) is None,
  )
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.holdings, 0)
}

///|
test "terminal Content uses the installed original Query occurrence" {
  let text = "FROM records |> WHERE id > 0 |> SELECT id |> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'ids.jsonl', max_rows = 10, max_bytes = 1024) |> RESULT file"
  let prepared = set_output_expression_prepared(text~, format=@frontend.Text)
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("one checked terminal serialization")
  }
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    10,
    1024,
    10000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let direct = @publication_host.client_serialization_plan_direct_occurrences(
    component, prepared,
  ).unwrap()
  let (stage, ordinal, task) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_binding_at(direct, 0),
    Some(CaptureTask(task)),
  )
  assert_true(
    select_request_source_input_at(
      prepared,
      direct,
      0,
      installed_serialization_source_requirement(prepared, component, direct),
      None,
      _ => (),
    )
    is @sourceviews.QueryRoute(_),
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let original = prepare_local_query_occurrence_requirement(
    prepared,
    direct,
    0,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let acquisition = original_row_acquisition_fixture(original)
  let capacity = installed_row_capture_capacity(acquisition).unwrap()
  assert_true(physical_equal(capacity.requirement, original))
  assert_true(
    @publication_host.client_query_requirement_matches_original_query_time(
      prepared,
      stage,
      ordinal,
      capacity.requirement,
      None,
    ),
  )
  assert_true(
    prepare_local_query_occurrence_requirement(
      prepared,
      direct,
      1,
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(MissingStage),
  )
  let foreign = set_output_expression_prepared(text~, format=@frontend.Text)
  let foreign_requirement = original_row_requirement(foreign)
  assert_eq(
    @planning.query_requirement_cid(foreign_requirement),
    @planning.query_requirement_cid(original),
  )
  assert_false(
    @publication_host.client_query_requirement_matches_original_query_time(
      prepared,
      stage,
      ordinal,
      foreign_requirement,
      None,
    ),
  )
  assert_true(
    prepare_local_query_occurrence_requirement(
      foreign,
      direct,
      0,
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(Sequences),
  )
}
