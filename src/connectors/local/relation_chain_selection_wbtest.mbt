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
