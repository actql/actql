///|
// Same SQL and checked fixture publication; no installed physical grant or Run
// evidence is supplied by this bounded component diagnostic.
fn set_output_expression_prepared(
  text~ : String = "WITH chosen AS (SELECT id FROM records WHERE amount >= 20 UNION ALL SELECT id FROM records WHERE amount IS NULL ORDER BY 0 - id LIMIT 2) SELECT id FROM chosen ORDER BY id",
  format~ : @frontend.Format = @frontend.Sql,
) -> @publication_host.PreparedClientProgram raise {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let body = @json.parse(source_query_original_environment)
  guard body is Object(root) &&
    root["schema_snapshots"] is Array(snapshots) &&
    snapshots[0] is Object(snapshot) else {
    abort("fixture snapshot")
  }
  let publication : Json = {
    "environmentCid": "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    "aliases": [
      {
        "name": "records",
        "sourceRef": snapshot["source_ref"],
        "sourceViewContractCid": snapshot["source_view_contract_cid"],
        "schemaContractCid": snapshot["carrier_schema_contract_cid"],
      },
    ],
  }
  let selected = @source_publication.prepare_published_query_environment(
    environment,
    publication.stringify(),
  ).unwrap()
  let (lowered, catalog) = @source_publication.lower_prepared_published_query(
    selected,
    environment,
    text,
    format,
    None,
    public_primary=true,
  ).unwrap()
  @publication_host.prepare_parsed_effect_free_client_program(
    lowered.program.unwrap(),
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
    source_catalog=Some(catalog),
  ).unwrap()
}

///|
test "set output expression Whole Source preparation retains its original graph" {
  let prepared = set_output_expression_prepared()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "set-output-expression",
  ).unwrap()
  assert_true(installed_managed_run_purpose_supported(prepared))
  let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(direct),
    1,
  )
  guard select_request_source_input_at(
      prepared,
      direct,
      0,
      CheckedRoute,
      None,
      _ => (),
    )
    is @sourceviews.WholeInputRoute(original) else {
    fail("set expression must use the original Whole input")
  }
  let source = prepare_installed_catalog_whole_source_capacity(
    prepared,
    original,
    contracts,
    "duckdb",
    installed_row_input_policy(10000, 10000000, 110101, 2, 10000),
  ).unwrap()
  let (graph, (source_retained, source_execution)) = installed_capture_source_decisions(
    Pure(prepared),
    direct,
    [
      InstalledWholeMaterial(
        0,
        source.original,
        @row_source_host.row_input_acquisition_limits(source.acquisition),
        source.reader,
      ),
    ].iter(),
  ).unwrap()
  let sequences = prepare_client_local_sequences_owned(
    Pure(prepared),
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    complete_input_rows=None,
  ).unwrap()
  let decision = graph.direct_source_decision(0).unwrap()
  assert_true(decision.matches_whole_read(source.original))
  guard decision.delivery is @graph.Supply(ports) else {
    fail("the Whole acquisition must supply its checked consumers")
  }
  let expected_ports = @graph.graph_whole_source_ports(graph, source.original).collect()
  assert_false(ports.is_empty())
  assert_eq(ports.length(), expected_ports.length())
  let receiving_slots = Set([])
  for index, port in ports {
    let expected = expected_ports[index]
    assert_eq((port.consumer, port.input), (expected.consumer, expected.input))
    assert_eq(
      @strategy.graph_task_input_origin_at(graph, port.consumer, port.input),
      Some(@strategy.local_input_slot_origin(expected)),
    )
    assert_false(receiving_slots.contains((port.consumer, port.input)))
    receiving_slots.insert((port.consumer, port.input))
  }
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  assert_eq(sequences.length(), @strategy.graph_task_count(graph))
  let operations = Set([])
  for task, sequence in sequences {
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    assert_true(
      physical_equal(@execution.generated_sequence_owner(sequence), owner),
    )
    assert_eq(
      @execution.generated_sequence_step_count(sequence),
      interval.end - interval.first,
    )
    for step in interval.first..<interval.end {
      assert_eq(
        @strategy.graph_stage_operation_task(graph, interval.unit, step),
        Some(task),
      )
      assert_eq(
        @execution.generated_sequence_step_index_at(
          sequence,
          step - interval.first,
        ),
        Some(step),
      )
      assert_false(operations.contains((interval.unit, step)))
      operations.insert((interval.unit, step))
    }
  }
  let result = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_true(
    @strategy.graph_task_output_ports(graph, result)
    .unwrap()
    .iter()
    .any(port => port is @graph.TaskNamedOutput(_)),
  )
  let first = @strategy.graph_captured_prefix(graph)
  let tail = sequences[first:sequences.length()].to_owned()
  let max_rows = Int32::max(
    @publication_host.prepared_client_values_max_rows(prepared),
    @row_source_host.row_input_acquisition_max_rows(source.acquisition),
  )
  let capacity_plan = client_local_capacity_plan(
    tail,
    max_rows,
    scalar_values=true,
    graph=Some(graph),
    graph_offset=first,
  )
  let inputs = Array::makei(tail.length(), index => {
    @strategy.graph_task_input_count(graph, first + index).unwrap()
  })
  let simultaneous = client_local_sequence_capacity_original(
    tail,
    @strategy.graph_task_count(graph),
    capacity_plan=Some(capacity_plan),
    retained_inputs=Some(inputs),
    max_rows~,
    simultaneous_graph=Some(graph),
  ).unwrap()
  let (required_retention, required_execution) = simultaneous.simultaneous.unwrap()
  assert_true(required_retention <= simultaneous.limits.retained_bytes)
  assert_true(required_execution > simultaneous.limits.execution_bytes)
  let finite = @resources.create_ledger(simultaneous.limits).unwrap()
  let before = @resources.ledger_usage(finite)
  assert_true(
    @resources.reserve_capacity(finite, required_retention, required_execution)
    is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(finite), before)
  // Quote-only ledgers exercise the exact aggregate on both axes. The
  // installed limit above remains the original finite ceiling.
  let exact_limits = {
    ..simultaneous.limits,
    retained_bytes: required_retention,
    execution_bytes: required_execution,
  }
  for (retained_short, execution_short) in [(1L, 0L), (0L, 1L)] {
    let short = @resources.create_ledger({
      ..exact_limits,
      retained_bytes: required_retention - retained_short,
      execution_bytes: required_execution - execution_short,
    }).unwrap()
    let before = @resources.ledger_usage(short)
    let reservation = @resources.reserve_capacity(
      short, required_retention, required_execution,
    )
    if retained_short > 0L {
      assert_true(reservation is Err(RetentionLimit))
    } else {
      assert_true(reservation is Err(ExecutionLimit))
    }
    assert_eq(@resources.ledger_usage(short), before)
  }
  let exact = @resources.create_ledger(exact_limits).unwrap()
  let token = @resources.reserve_capacity(
    exact, required_retention, required_execution,
  ).unwrap()
  assert_true(
    @resources.capacity_reservation_matches(
      exact, token, required_retention, required_execution,
    ),
  )
  @resources.settle_capacity(exact, token).unwrap()
  let returned = @resources.ledger_usage(exact)
  assert_eq(
    (
      returned.live_reservations,
      returned.held_bytes,
      returned.reserved_retention_bytes,
      returned.reserved_execution_bytes,
    ),
    (0, 0L, 0L, 0L),
  )
  let runtime_capacity = client_local_sequence_capacity_original(
    tail,
    @strategy.graph_task_count(graph),
    capacity_plan=Some(capacity_plan),
    retained_inputs=Some(inputs),
    max_rows~,
  ).unwrap()
  assert_eq(
    runtime_capacity.limits.retained_bytes,
    client_local_retained_byte_ceiling(),
  )
  assert_eq(
    runtime_capacity.limits.execution_bytes,
    client_local_execution_byte_ceiling(),
  )
  // The simultaneous execution inventory above cannot fit. Installed runs
  // meter each actual transfer with the original finite Ledger.
  let rows = installed_capture_rows(prepared, graph, [], [source])
  assert_eq(rows.metered, Some(max_rows))
  let runtime = prepare_installed_compute_preparation(
    Pure(prepared),
    QuoteCheckedContent(NoEffectContent),
    sequences,
    rows,
    installed_source_plan_capacities([], [source], None).unwrap(),
    [10000000L],
    [239908928L],
    false,
    _ => [],
    physical_graph=Some(graph),
    whole_inputs=true,
  ).unwrap()
  assert_true(physical_equal(runtime.capacity_plan.graph.unwrap(), graph))
  assert_eq(
    runtime.capacity_plan.imports.values.max_work,
    runtime.capacity_plan.exports.values.max_work,
  )
  let plan = prepare_installed_managed_whole_source_plan(
    prepared,
    request,
    source,
    10000000L,
    239908928L,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    retained_output=false,
    provider_factory=_ => [],
  ).unwrap()
  assert_true(physical_equal(plan.prepared, prepared))
  assert_true(physical_equal(plan.request, request))
  assert_true(physical_equal(plan.whole_sources[0], source))
  assert_true(
    plan.graph
    .direct_source_decision(0)
    .unwrap()
    .matches_whole_read(source.original),
  )
  let (selector_retained, _) = installed_direct_occurrences_layout(1).unwrap()
  assert_eq(
    plan.limits.retained_bytes,
    runtime.limits.retained_bytes + selector_retained + source_retained,
  )
  assert_eq(
    plan.limits.execution_bytes,
    runtime.limits.execution_bytes + selector_retained + source_execution,
  )
  assert_eq(plan.limits.transfer_bytes, runtime.limits.transfer_bytes)
}
