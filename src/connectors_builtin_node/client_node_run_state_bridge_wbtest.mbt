///|
test "unpublished prework stop requires an accepted cancellation and claimed Run" {
  let facts : ClientNodeUnpublishedStopFacts = {
    failure_observed: false,
    unresolved_model_calls: false,
    prework_cancellation: true,
  }
  assert_true(node_values_prework_stop_storage_matches(Some(facts), true, true))
  assert_false(
    node_values_prework_stop_storage_matches(Some(facts), false, true),
  )
  assert_false(
    node_values_prework_stop_storage_matches(Some(facts), true, false),
  )
  assert_false(
    node_values_prework_stop_storage_matches(
      Some({ ..facts, failure_observed: true, }),
      true,
      true,
    ),
  )
  assert_false(
    node_values_prework_stop_storage_matches(
      Some({ ..facts, unresolved_model_calls: true, }),
      true,
      true,
    ),
  )
  assert_true(
    node_values_prework_stop_storage_matches(
      Some({ ..facts, prework_cancellation: false, failure_observed: true, }),
      false,
      true,
    ),
  )
}
