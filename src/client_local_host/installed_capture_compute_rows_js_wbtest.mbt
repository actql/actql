///|
// Actual checked Catalog/Query/listing and the existing Compute constructor.
// No physical Source, Effect permission or normal artifact is issued here.
test "captured Source row bounds survive into the same Compute configuration" {
  let (declaration, environment) = original_keyed_declaration_environment(
    listing_maximum=1000L,
    listing_bytes=1000000L,
  )
  let document =
    #|{"version":"actql/0.1","id":"original-listing-compute-bounds","stages":[{"id":"capture","inputs":{"files":{"connector":"content-fixture","resource":"files","request":{"paths":null,"glob":null}}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["name","resource","version"]}}},{"id":"compute","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["name"]}},{"select":["name","resource","version"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["name","resource","version"]}}}],"results":{"rows":{"from":{"stage":"compute","result":"rows"}}}}
  let prepared = original_prefix_prepared_fixture(
    source=true,
    environment_override=Some(environment),
    document_override=Some(document),
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let requirement = prepare_local_query_requirement(
    prepared,
    0,
    0,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let acquisition = @row_source_host.prepare_row_acquisition(
    declaration,
    requirement,
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    read_limits=None,
  ).unwrap()
  let capture = installed_row_capture_capacity(acquisition).unwrap()
  assert_true(physical_equal(capture.requirement, requirement))
  let domain = installed_capture_rows(
    prepared,
    @publication_host.prepared_client_graph(prepared),
    [capture],
    [],
  )
  let sequences = prepare_client_local_sequences_owned(
    Pure(prepared),
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    compute_rows=Some(domain),
    complete_input_rows=None,
  ).unwrap()
  let compute = prepare_installed_compute_preparation(
    Pure(prepared),
    QuoteCheckedContent(NoEffectContent),
    sequences,
    domain,
    installed_source_plan_capacities([capture], [], None).unwrap(),
    [0L],
    [0L],
    true,
    _ => [],
    whole_inputs=false,
  ).unwrap()
  let rows = Int64::min(
    @planning.query_requirement_guards(requirement).max_rows.to_int64(),
    @row_source_host.row_acquisition_listing_report_bounds(acquisition).unwrap().0,
  ).to_int()
  assert_true(rows > 100)
  assert_eq(
    compute.configuration.capacity_plan.imports.values.max_work,
    compute.configuration.capacity_plan.exports.values.max_work,
  )
  assert_eq(compute.capacity_plan.imports.max_rows, rows)
  assert_eq(compute.capacity_plan.exports.max_rows, rows)
  assert_eq(compute.configuration.capacity.max_rows, rows)
  assert_eq(compute.capacity_plan.execution.rows.max_rows, rows)
  let publication = client_node_publication_limits_original(
    1000000,
    compute.capacity_plan,
  ).unwrap()
  assert_eq(publication.max_rows, rows)
  assert_eq(publication.max_result_order_work, rows)
  assert_true(publication.max_result_workspace_entries >= 2 * rows)
  let row_index_floor = @execution.preparation_representation_cost({
    record_headers: 1L,
    reference_slots: 0L,
    scalar_words: rows.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  assert_true(compute.capacity_plan.metadata_retained_bytes >= row_index_floor)
  // A Source envelope does not change the unrelated Values default.
  assert_eq(
    @publication_host.client_standard_values_sequence_limits().max_rows,
    100,
  )
  let saved_rows = Array::makei(256, index => {
    "{\"id\":" + index.to_string() + "}"
  })
  let receiving = source_capture_restoration_capacity(
    "",
    saved_rows,
    input_columns=1,
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(receiving)
  let execution = @execution.execution_capacity_execution_bytes(receiving)
  let from_view = {
    ..capture,
    retained_bytes: retained,
    execution_bytes: execution,
  }
  let live = installed_source_plan_capacities([from_view], [], None).unwrap()
  let saved = [(retained, execution)]
  let limits = fn(source_capacities) {
    prepare_installed_compute_preparation(
      Pure(prepared),
      QuoteCheckedContent(NoEffectContent),
      sequences,
      domain,
      source_capacities,
      [0L],
      [0L],
      true,
      _ => [],
      whole_inputs=false,
    ).unwrap().limits
  }
  let live_limits = limits(live)
  let saved_limits = limits(saved)
  assert_eq(live_limits, saved_limits)
  assert_eq(saved_limits.transfer_bytes, compute.limits.transfer_bytes)
  assert_eq(
    saved_limits.retained_bytes,
    compute.limits.retained_bytes - capture.retained_bytes + retained,
  )
  assert_true(saved_limits.execution_bytes >= execution)
  for limit in [live_limits, saved_limits] {
    let other_retained = limit.retained_bytes - retained
    for shortage in [0L, 1L] {
      let ledger = @resources.create_ledger(limit).unwrap()
      let sibling = @resources.reserve_capacity(
        ledger,
        other_retained + shortage,
        0L,
      ).unwrap()
      let before = @resources.ledger_usage(ledger)
      let claim = @resources.reserve_attempt(ledger, 0L, retained, execution)
      if shortage == 0L {
        @resources.settle_reservation(ledger, claim.unwrap()).unwrap()
      } else {
        assert_true(claim is Err(@resources.RetentionLimit))
      }
      assert_eq(@resources.ledger_usage(ledger).reserved_transfer_bytes, 0L)
      assert_eq(
        @resources.ledger_usage(ledger).reserved_retention_bytes,
        before.reserved_retention_bytes,
      )
      @resources.settle_capacity(ledger, sibling).unwrap()
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    }
  }
}
