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
    reconciliation_required: false,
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
      reconciliation_required: false,
      prework_cancellation: false,
      failure_observed: true,
    })
    is Ok(wire) &&
    wire.contains("\"status\":\"failed\""),
  )
  assert_eq(requested.val, 2)
}

///|
test "unpublished Run exposes the original budget diagnostic only after confirmed failure" {
  let original : ClientNodeUnpublishedRunOriginal = {
    run_id: "00000000-0000-0000-0000-000000000001",
    cancelled: false,
    dispatch_reserved: true,
    physical_start_claimed: true,
    effect_owner_required: false,
  }
  let failed : ClientNodeUnpublishedStopFacts = {
    failure_observed: true,
    unresolved_model_calls: false,
    unresolved_effects: false,
    reconciliation_required: false,
    prework_cancellation: false,
  }
  let message = "original closed budget message"
  fn issue(
    run,
    live,
    stop : ClientNodeUnpublishedStopFacts?,
    diagnostic,
    publication_refusal : @resources.PublicationByteRefusal?,
  ) {
    issue_node_unpublished_run_state(
      run,
      "2026-12-11T00:00:00.000Z",
      live,
      stop.map(_ => () => ["result"]),
      stop,
      diagnostic,
      None,
      publication_refusal~,
    ).unwrap()
  }
  let confirmed = issue(original, false, Some(failed), Some(message), None)
  assert_true(confirmed.contains("\"status\":\"failed\""))
  assert_true(confirmed.contains("\"code\":\"ACTQL_E_UNPUBLISHED_RUN\""))
  assert_true(confirmed.contains("\"message\":\"" + message + "\""))
  let no_diagnostic = issue(original, false, Some(failed), None, None)
  assert_true(
    no_diagnostic.contains("\"message\":\"Run ended before publication\""),
  )
  let publication_refusal = client_program_snapshot_capacity_failure(
    Err(
      PublicationCapacityExceeded({
        dimension: RetentionLimit,
        requested: 170200712L,
        available: 86111174L,
        limit: 536870912L,
      }),
    ),
  )
  let capacity_message = "Publication capacity exceeded: retained_bytes limit (requested 170200712 additional bytes, 86111174 bytes available, limit 536870912 bytes)"
  assert_eq(
    publication_refusal,
    Some({
      dimension: RetentionLimit,
      requested: 170200712L,
      available: 86111174L,
      limit: 536870912L,
    }),
  )
  assert_eq(
    client_program_snapshot_capacity_failure(Err(ForeignOriginal)),
    None,
  )
  for effect_owner_required in [false, true] {
    let capacity_refused = issue(
      { ..original, effect_owner_required, },
      false,
      Some(failed),
      Some(message),
      publication_refusal,
    )
    assert_true(capacity_refused.contains("\"status\":\"failed\""))
    assert_true(
      capacity_refused.contains("\"code\":\"ACTQL_E_EXECUTION_LIMIT\""),
    )
    assert_true(capacity_refused.contains(capacity_message))
  }
  for
    case in [
      (original, true, None, "running"),
      (original, false, None, "needs_reconciliation"),
      (
        original,
        false,
        Some({ ..failed, unresolved_model_calls: true, }),
        "needs_reconciliation",
      ),
      (
        original,
        false,
        Some({ ..failed, unresolved_effects: true, }),
        "needs_reconciliation",
      ),
      ({ ..original, cancelled: true, }, false, Some(failed), "cancelled"),
    ] {
    let (run, live, stop, status) = case
    let wire = issue(run, live, stop, Some(message), publication_refusal)
    assert_true(wire.contains("\"status\":\"" + status + "\""))
    assert_false(wire.contains("\"terminal_error\""))
  }
}
