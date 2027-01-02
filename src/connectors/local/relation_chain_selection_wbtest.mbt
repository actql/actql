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
        received_rows=managed_input_row_bounds([received[index]]),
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

///|
test "prepaid Relation quotes retain each checked output independently of child scratch" {
  let limits = scalar_count_text_chain_limits()
  let measurement = scalar_count_text_chain_measurement()
  let text_limit = limits.rows.output_values.max_text_bytes
  for (bounded, expected) in [(true, 16), (false, text_limit)] {
    let source_steps = if bounded {
      // chr supplies the checked four-byte bound for the same two values.
      (
        #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"codepoint":{"type":"number","nullable":false}},"rows":[{"id":1,"codepoint":128512},{"id":2,"codepoint":233}]},"as":"seed"},
        #|{"from":"seed","derive":{"label":"chr(codepoint)"}},
        #|{"select":["id","label"]}]
      )
    } else {
      (
        #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":1,"label":"😀"},{"id":2,"label":"é"}]},"as":"seed"}]
      )
    }
    let (sequence, read, _) = chain_lifetime_fixture(
      (
        #|[{"from":"source","append":{"with":"source"},"as":"both"},
        #|{"from":"both","select":["id"],"as":"numeric"},
        #|{"from":"numeric","sort":[{"field":"id","dir":"asc","nulls":"last"}]}]
      ),
      source_steps~,
    )
    let source_rows = @execution.producer_read_row_count(read)
    assert_eq(source_rows, 2)
    let demand = local_prepaid_relation_demand(
      sequence,
      limits.rows.output_values,
      () => None,
      (_, _, _) => Some(source_rows),
    ).unwrap()
    assert_eq(demand.text_bytes, expected)
    let selected = prepare_relation_children(sequence, limits, measurement, [])
      .unwrap()
      .unwrap()
    let pricing : LocalPrepaidRelationPricing = {
      original_limits: limits,
      original_measurement: measurement,
      step_rows: demand.step_rows,
    }
    let mut earlier_holdings = 0L
    let mut execution_peak = 0L
    for index, child in selected {
      let step = @execution.generated_sequence_step_index_at(sequence, index).unwrap()
      let interval = @execution.select_generated_sequence_step(sequence, step).unwrap()
      let occurrence = demand.step_rows.get(step).unwrap()
      let text = if index == 0 { expected } else { 0 }
      assert_eq(occurrence.output, 4)
      assert_eq(occurrence.output_text_bytes, text)
      let child_limits = {
        ..limits,
        rows: {
          ..limits.rows,
          output_values: { ..limits.rows.output_values, max_text_bytes: text, },
        },
      }
      let capacity = managed_provider_relation_quote(
        child.provider,
        interval,
        child_limits,
        measurement,
        observed_output=true,
        received_rows=managed_input_row_bounds([4]),
      ).unwrap()
      execution_peak = Int64::max(
        execution_peak,
        earlier_holdings + capacity.execution_bytes,
      )
      earlier_holdings += capacity.retained_bytes
    }
    let capacity = selected_relation_chain_capacity(
      sequence,
      limits,
      measurement,
      selected,
      pricing=Some(pricing),
    ).unwrap()
    let controls = 3L * 256L +
      512L +
      local_provider_selection_recipe_field_bytes
    assert_eq(
      capacity.execution_bytes,
      Int64::max(
        capacity.retained_bytes,
        Int64::max(execution_peak, earlier_holdings) + controls,
      ),
    )
  }
}
