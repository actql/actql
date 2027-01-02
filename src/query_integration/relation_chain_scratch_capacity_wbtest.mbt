///|
test "ordinary keyed count chain reserves only one cleaned child scratch envelope" {
  check_ordinary_keyed_count_chain_scratch_capacity()
}

///|
fn check_ordinary_keyed_count_chain_scratch_capacity() -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    count=true,
    count_filter_chain=true,
    keyed_count_filter_chain=true,
  )
  let sequence = dispatch_test_generated(run)[0]
  let limits = dispatch_test_limits()
  let registry = search_registry()
  let installed = @local_connector.prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [sequence],
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
    1,
  ).unwrap()
  let provider = @local_connector.local_module_managed_provider(
    installed, 0, sequence,
  ).unwrap()
  let capacity = @local_connector.managed_provider_capacity(provider, sequence).unwrap()
  let base = @execution.generated_sequence_capacity(
    sequence,
    limits.local_execution,
    limits.guards,
  ).unwrap()
  let mut retained = 0L
  let mut peak = 0L
  let count = @execution.generated_sequence_step_count(sequence)
  assert_eq(count, 3)
  for index in 0..<count {
    let step = @execution.generated_sequence_step_index_at(sequence, index).unwrap()
    let selected = @execution.select_generated_sequence_step(sequence, step).unwrap()
    // Select the original built-in child's actual recipe. A keyed aggregate
    // can retain the generic envelope even beside bounded leaf children.
    let child_provider = @local_connector.local_bounded_relation_provider(
      limits.local_execution,
      limits.guards,
      selected,
    ).unwrap()
    let child = @local_connector.managed_provider_capacity(
      child_provider, selected,
    ).unwrap()
    // The active child's execution includes its new output. Only outputs
    // of already completed children are held in addition to that envelope.
    peak = Int64::max(peak, retained + child.execution_bytes)
    retained += child.retained_bytes
  }
  assert_eq(capacity.retained_bytes, base.retained_bytes)
  // Two fixed preparation handles coexist with child and output custody:
  // input selection and the common read cursor, 256 bytes each.
  assert_eq(
    capacity.execution_bytes,
    Int64::max(
      base.retained_bytes,
      peak +
      count.to_int64() * 256L +
      512L +
      capacity_evidence_selection_bytes(),
    ),
  )
  @strategy.stop_captured_dag(run)
  @mock.close_mock_query_issuer(issuer)
}
