///|
test "a pre-work stop requires cancellation and returned live custody" {
  let observed : ClientNodeValuesPreworkStopFacts = {
    aborted: true,
    source_or_compute_entered: false,
    compute_attempted: false,
    setup_returned: true,
    source_returned: true,
    cleanup_returned: true,
    execution_bound: false,
  }
  assert_true(client_node_values_prework_cleanup_ready(observed, false))
  for
    facts in [
      { ..observed, aborted: false, },
      { ..observed, source_or_compute_entered: true, },
      { ..observed, compute_attempted: true, },
      { ..observed, setup_returned: false, },
      { ..observed, source_returned: false, },
      { ..observed, cleanup_returned: false, },
      { ..observed, execution_bound: true, },
    ] {
    assert_false(client_node_values_prework_cleanup_ready(facts, false))
  }
  assert_false(client_node_values_prework_cleanup_ready(observed, true))
}
