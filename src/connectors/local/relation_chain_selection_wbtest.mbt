///|
fn relation_chain_reclaimed_prefix(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  family : Array[ManagedProvider],
) -> Int32 {
  let selected = prepare_relation_children(
      sequence, limits, measurement, family,
    )
    .unwrap()
    .unwrap()
  selected_relation_chain_reclaimed_prefix(
    sequence, limits, measurement, selected,
  )
}

///|
fn bounded_relation_chain_capacity(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  family : Array[ManagedProvider],
  pricing~ : LocalPrepaidRelationPricing? = None,
) -> @execution.ExecutionCapacity? {
  guard prepare_relation_children(sequence, limits, measurement, family)
    is Ok(Some(selected)) else {
    return None
  }
  selected_relation_chain_capacity(
    sequence,
    limits,
    measurement,
    selected,
    pricing~,
  )
}

///|
fn bounded_relation_chain_execution_state(
  sequence : @execution.GeneratedSequence,
  inputs : Array[ManagedProviderInput],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_value_bytes : Int32,
  numeric : @execution.NumericAggregateExecution?,
  family : Array[ManagedProvider],
) -> Result[
  (ManagedProviderExecution, RelationChainExecutionState),
  @connector.FixedComputeIssue,
] {
  match prepare_relation_children(sequence, execution, measurement, family) {
    Ok(Some(selected)) =>
      selected_relation_chain_execution_state(
        sequence, inputs, execution, measurement, max_value_bytes, numeric, selected,
      )
    Ok(None) => Err(@connector.ComputeUnsupported)
    Err(issue) => Err(issue)
  }
}

///|
test "one selected Relation chain reprices every child on the same receiving rows" {
  let (sequence, source, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","append":{"with":"source"},"as":"combined"},
      #|{"from":"combined","group":{"by":[],"aggregates":{"m":{"fn":"max","field":"id"}}},"as":"max"},
      #|{"from":"max","select":["m"]}]
    ),
  )
  let original = chain_lifetime_limits()
  let measurement = chain_lifetime_measurement()
  let discovered = local_bounded_relation_provider(
    original, measurement, sequence,
  ).unwrap()
  let owners = discovered.relation_children
  assert_eq(owners.length(), 3)
  let count = @execution.producer_read_row_count(source)
  let small = {
    ..original,
    rows: {
      ..original.rows,
      max_rows: 2 * count,
      operation_entries: 100,
      input_values: { ..original.rows.input_values, max_nodes: 100, },
      output_values: { ..original.rows.output_values, max_nodes: 100, },
    },
  }
  let received = [2 * count, 2 * count, 1]
  for index, child in owners {
    let step = @execution.generated_sequence_step_index_at(sequence, index).unwrap()
    let interval = @execution.select_generated_sequence_step(sequence, step).unwrap()
    let quote = fn(limits) {
      managed_provider_relation_quote(
        child.provider,
        interval,
        limits,
        measurement,
        observed_output=false,
        received_rows=Some(received[index]),
      ).unwrap()
    }
    let full = quote(original)
    let reduced = quote(small)
    assert_true(reduced.retained_bytes <= full.retained_bytes)
    assert_true(reduced.execution_bytes < full.execution_bytes)
    assert_true(
      physical_equal(
        discovered.relation_children[index].provider,
        child.provider,
      ),
    )
  }
  let large_chain = selected_relation_chain_capacity(
    sequence, original, measurement, owners,
  ).unwrap()
  let small_chain = selected_relation_chain_capacity(
    sequence, small, measurement, owners,
  ).unwrap()
  assert_true(small_chain.execution_bytes < large_chain.execution_bytes)
}
