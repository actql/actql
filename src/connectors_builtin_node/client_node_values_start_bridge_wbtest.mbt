///|
test "a pre-work stop is limited to the original claim after custody returns" {
  let claim = Ref(0)
  let observed : ClientNodeValuesPreworkStopFacts = {
    aborted: true,
    source_or_compute_entered: false,
    compute_attempted: false,
    setup_returned: true,
    source_returned: true,
    cleanup_returned: true,
    execution_bound: false,
  }
  assert_true(node_values_prework_stop_matches(claim, claim, observed, false))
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
    assert_false(node_values_prework_stop_matches(claim, claim, facts, false))
  }
  assert_false(node_values_prework_stop_matches(claim, Ref(0), observed, false))
  assert_false(node_values_prework_stop_matches(claim, claim, observed, true))
}
