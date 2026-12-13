///|
test "unpublished prework state issuance refuses foreign stop facts before reading claim results" {
  let original : ClientNodeUnpublishedRunOriginal = {
    run_id: "00000000-0000-0000-0000-000000000001",
    cancelled: true,
    dispatch_reserved: true,
    physical_start_claimed: true,
    effect_owner_required: false,
  }
  let facts : ClientNodeUnpublishedStopFacts = {
    failure_observed: false,
    unresolved_model_calls: false,
    unresolved_effects: false,
    prework_cancellation: true,
  }
  let requested = Ref(0)
  fn issue(selected, stop) {
    issue_node_unpublished_run_state(
      selected,
      "2026-12-11T00:00:00.000Z",
      false,
      Some(() => {
        requested.val += 1
        ["result"]
      }),
      Some(stop),
      None,
      None,
    )
  }
  assert_eq(issue({ ..original, cancelled: false, }, facts), Err(2))
  assert_eq(
    issue({ ..original, physical_start_claimed: false, }, facts),
    Err(2),
  )
  assert_eq(issue(original, { ..facts, failure_observed: true, }), Err(2))
  assert_eq(issue(original, { ..facts, unresolved_model_calls: true, }), Err(2))
  assert_eq(requested.val, 0)
  assert_true(
    issue(original, facts) is Ok(wire) &&
    wire.contains("\"status\":\"cancelled\""),
  )
  assert_true(
    issue({ ..original, cancelled: false, }, {
      ..facts,
      prework_cancellation: false,
      failure_observed: true,
    })
    is Ok(wire) &&
    wire.contains("\"status\":\"failed\""),
  )
  assert_eq(requested.val, 2)
}
