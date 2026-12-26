///|
fn observation(
  name : String,
  state : @run_publication.ResultAvailabilityState,
  reason : @run_publication.ResultAvailabilityReason,
) -> @run_publication.ResultAvailability {
  { name, state, reason, }
}

///|
test "Effect-only Run state has no public availability and preserves lifecycle actions" {
  let statuses : Array[@run_publication.RunOutcomeStatus] = [
    Preparing,
    Running,
    Resuming,
    Succeeded,
    Failed,
    Cancelled,
  ]
  for status in statuses {
    assert_true(
      @run_publication.validate_run_state(
        status,
        [],
        [],
        false,
        NoAction,
        false,
      )
      is Ok(_),
    )
    assert_true(
      @run_publication.validate_run_state(status, [], [], true, NoAction, false)
      is Err(AggregateMismatch),
    )
  }
  assert_true(
    @run_publication.validate_run_state(
      WaitingCheckpoint,
      [],
      [],
      false,
      ResolveCheckpoint,
      true,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      WaitingCheckpoint,
      [],
      [],
      false,
      NoAction,
      true,
    )
    is Err(ActionStatusMismatch),
  )
  assert_true(
    @run_publication.validate_run_state(
      NeedsReconciliation,
      [],
      [],
      false,
      Reconcile,
      false,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      NeedsReconciliation,
      [],
      [],
      false,
      ReconcileRun,
      false,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      NeedsReconciliation,
      [],
      [],
      false,
      NoAction,
      false,
    )
    is Err(ActionStatusMismatch),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      [],
      [],
      false,
      ReadResult(["hidden"]),
      false,
    )
    is Err(UnknownActionResult("hidden")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      [],
      [observation("hidden", Available, ConfirmedPresent)],
      true,
      NoAction,
      false,
    )
    is Err(ForeignAvailability("hidden")),
  )
  assert_eq(
    @run_publication.issue_succeeded_run_state(
      "run-effect",
      "2026-09-18T04:00:00.000Z",
      [],
      [],
      [],
      16384,
      256,
      8,
    ),
    Ok(
      "{\"next_action\":{\"kind\":\"none\"},\"result_availability\":{},\"result_available\":false,\"run_id\":\"run-effect\",\"status\":\"succeeded\",\"updated_at\":\"2026-09-18T04:00:00.000Z\",\"version\":\"actql-run-state/0.1\"}",
    ),
  )
}

///|
test "succeeded Run admits only availability actions or no action" {
  let available = [observation("answer", Available, ConfirmedPresent)]
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["answer"],
      available,
      true,
      ReadResult(["answer"]),
      false,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["answer"],
      available,
      true,
      ResolveCheckpoint,
      false,
    )
    is Err(ActionStatusMismatch),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["answer"],
      available,
      true,
      Reconcile,
      false,
    )
    is Err(ActionStatusMismatch),
  )
}

///|
test "succeeded Run remains terminal when Results are unavailable or unknown" {
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["answer"],
      [observation("answer", Unavailable, Deleted)],
      false,
      NoAction,
      false,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["answer"],
      [observation("answer", Unknown, StoreQueryFailed)],
      false,
      RefreshAvailability(["answer"]),
      false,
    )
    is Ok(_),
  )
}

///|
test "read and refresh actions bind exact eligible Result names" {
  let states = [
    observation("ready", Available, ConfirmedPresent),
    observation("gone", Unavailable, RetentionExpired),
    observation("uncertain", Unknown, VerificationPending),
  ]
  let declared = ["ready", "gone", "uncertain"]
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      declared,
      states,
      false,
      ReadResult(["gone"]),
      false,
    )
    is Err(ResultNotAvailable("gone")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      declared,
      states,
      false,
      ReadResult(["missing"]),
      false,
    )
    is Err(UnknownActionResult("missing")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      declared,
      states,
      false,
      RefreshAvailability(["ready"]),
      false,
    )
    is Err(ResultNotUnknown("ready")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      declared,
      states,
      false,
      ReadResult(["ready"]),
      false,
    )
    is Ok(_),
  )
}

///|
test "aggregate and inventory cover every declared Result exactly" {
  let partial = [
    observation("first", Available, ConfirmedPresent),
    observation("second", Unavailable, PolicyUnavailable),
  ]
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["first", "second"],
      partial,
      true,
      NoAction,
      false,
    )
    is Err(AggregateMismatch),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["first", "second"],
      [partial[0]],
      false,
      NoAction,
      false,
    )
    is Err(MissingAvailability("second")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["first"],
      [partial[0], partial[1]],
      false,
      NoAction,
      false,
    )
    is Err(ForeignAvailability("second")),
  )
  assert_true(
    @run_publication.validate_run_state(
      Succeeded,
      ["first", "second"],
      partial,
      false,
      ReadResult(["first"]),
      false,
    )
    is Ok(_),
  )
}

///|
test "checkpoint and reconciliation constraints remain disjoint" {
  let unavailable = [observation("answer", Unavailable, NotPublished)]
  assert_true(
    @run_publication.validate_run_state(
      WaitingCheckpoint,
      ["answer"],
      unavailable,
      false,
      ResolveCheckpoint,
      true,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      WaitingCheckpoint,
      ["answer"],
      unavailable,
      false,
      NoAction,
      true,
    )
    is Err(ActionStatusMismatch),
  )
  assert_true(
    @run_publication.validate_run_state(
      NeedsReconciliation,
      ["answer"],
      unavailable,
      false,
      Reconcile,
      false,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_run_state(
      Running,
      ["answer"],
      unavailable,
      false,
      ResolveCheckpoint,
      false,
    )
    is Err(ActionStatusMismatch),
  )
}

///|
test "succeeded Run state wire derives aggregate and action in MoonBit" {
  let observations = [
    observation("uncertain", Unknown, StoreQueryFailed),
    observation("ready", Available, ConfirmedPresent),
    observation("gone", Unavailable, RetentionExpired),
  ]
  let wire = @run_publication.issue_succeeded_run_state(
    "run-a",
    "2026-09-18T04:00:00.000Z",
    ["ready", "gone", "uncertain"],
    observations,
    [
      "2026-09-18T03:00:02.000Z", "2026-09-18T03:00:00.000Z", "2026-09-18T03:00:01.000Z",
    ],
    16384,
    256,
    8,
  )
  assert_eq(
    wire,
    Ok(
      "{\"next_action\":{\"kind\":\"refresh_availability\"," +
      "\"results\":[\"uncertain\"]},\"result_availability\":{" +
      "\"gone\":{\"observed_at\":\"2026-09-18T03:00:01.000Z\"," +
      "\"reason\":\"retention_expired\",\"state\":\"unavailable\"}," +
      "\"ready\":{\"observed_at\":\"2026-09-18T03:00:00.000Z\"," +
      "\"reason\":\"confirmed_present\",\"state\":\"available\"}," +
      "\"uncertain\":{\"observed_at\":\"2026-09-18T03:00:02.000Z\"," +
      "\"reason\":\"store_query_failed\",\"state\":\"unknown\"}}," +
      "\"result_available\":false,\"run_id\":\"run-a\"," +
      "\"status\":\"succeeded\"," +
      "\"updated_at\":\"2026-09-18T04:00:00.000Z\"," +
      "\"version\":\"actql-run-state/0.1\"}",
    ),
  )
}

///|
test "succeeded Run state offers only confirmed available Results" {
  let wire = @run_publication.issue_succeeded_run_state(
    "run-a",
    "2026-09-18T04:00:00.000Z",
    ["second", "first"],
    [
      observation("second", Unavailable, Deleted),
      observation("first", Available, ConfirmedPresent),
    ],
    ["2026-09-18T03:00:01.000Z", "2026-09-18T03:00:00.000Z"],
    16384,
    256,
    8,
  )
  assert_true(wire is Ok(value) && value.contains("\"results\":[\"first\"]"))
  assert_true(
    @run_publication.issue_succeeded_run_state(
      "run-a",
      "invalid",
      ["first"],
      [observation("first", Available, ConfirmedPresent)],
      ["2026-09-18T03:00:00.000Z"],
      16384,
      256,
      8,
    )
    is Err(InvalidObservationTime("run")),
  )
}

///|
test "unpublished Effect-free Run state preserves uncertainty and failure" {
  let at = "2026-09-25T01:00:00.000Z"
  let running = @run_publication.issue_effect_free_unpublished_run_state_wire(
    "run-a",
    at,
    ["second", "first"],
    true,
    false,
    16384,
    256,
    8,
  )
  assert_true(
    running is Ok(wire) &&
    wire.contains("\"status\":\"running\"") &&
    wire.contains("\"reason\":\"not_published\"") &&
    wire.contains("\"next_action\":{\"kind\":\"none\"}"),
  )
  let failed = @run_publication.issue_effect_free_unpublished_run_state_wire(
    "run-a",
    at,
    ["first"],
    true,
    true,
    16384,
    256,
    8,
  )
  assert_true(
    failed is Ok(wire) &&
    wire.contains("\"status\":\"failed\"") &&
    wire.contains("\"code\":\"ACTQL_E_UNPUBLISHED_RUN\"") &&
    wire.contains("\"next_action\":{\"kind\":\"none\"}"),
  )
  assert_true(
    @run_publication.issue_effect_free_unpublished_run_state_wire(
      "run-a",
      at,
      ["first"],
      false,
      false,
      16384,
      256,
      8,
    )
    is Ok(wire) &&
    wire.contains("\"status\":\"preparing\""),
  )
  assert_true(
    @run_publication.issue_effect_free_unpublished_run_state_wire(
      "run-a",
      at,
      ["first"],
      false,
      true,
      16384,
      256,
      8,
    )
    is Err(ActionStatusMismatch),
  )
  assert_true(
    @run_publication.issue_effect_free_unpublished_run_state_wire(
      "run-a",
      at,
      ["first", "first"],
      true,
      true,
      16384,
      256,
      8,
    )
    is Err(DuplicateDeclaredResult("first")),
  )
}

///|
test "cancellation request and physical stop are independent observations" {
  assert_eq(
    @run_publication.issue_run_control_observation_wire(
      3, true, false, false, false,
    ),
    Ok(
      "{\"cancellation_requested\":true,\"physical_stop\":\"unknown\",\"revision\":3}",
    ),
  )
  assert_eq(
    @run_publication.issue_run_control_observation_wire(
      4, true, true, false, false,
    ),
    Ok(
      "{\"cancellation_requested\":true,\"physical_stop\":\"confirmed\",\"revision\":4}",
    ),
  )
  assert_eq(
    @run_publication.issue_run_control_observation_wire(
      5, false, false, false, true,
    ),
    Ok(
      "{\"cancellation_requested\":false,\"physical_stop\":\"confirmed\",\"revision\":5}",
    ),
  )
  assert_true(
    @run_publication.issue_run_control_observation_wire(
      -1, true, true, false, false,
    )
    is Err(ActionStatusMismatch),
  )
  let cancelled = @run_publication.issue_effect_free_unpublished_run_state_wire(
    "cancelled-run",
    "2026-09-26T00:00:00.000Z",
    ["answer"],
    true,
    false,
    8192,
    128,
    16,
    cancelled_before_start=true,
  ).unwrap()
  assert_true(cancelled.contains("\"status\":\"cancelled\""))
  assert_true(cancelled.contains("\"reason\":\"not_published\""))
}

///|
test "Effect-free unknown execution uses Run reconciliation" {
  let wire = @run_publication.issue_effect_free_unpublished_run_state_wire(
    "run-unknown",
    "2026-09-27T00:00:00.000Z",
    ["answer"],
    true,
    false,
    8192,
    128,
    16,
    execution_unknown=true,
    failure_code=Some("ACTQL_E_EFFECT_TARGET_REFUSED"),
    failure_message=Some("The Effect target was refused"),
  ).unwrap()
  assert_true(wire.contains("\"status\":\"needs_reconciliation\""))
  assert_true(
    wire.contains(
      "\"next_action\":{\"kind\":\"reconcile_run\",\"reason\":\"execution_unknown\"}",
    ),
  )
  assert_false(wire.contains("\"effects\""))
  assert_false(wire.contains("\"terminal_error\""))
  let stopped = @run_publication.prepare_run_state_observation(
    wire,
    "run-unknown",
    1L,
    8192,
    128,
    16,
    control=Some({
      revision: 3,
      cancellation_requested: true,
      physically_unstarted: false,
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed: true,
    }),
  ).unwrap()
  let stopped_wire = stopped.wire(1L).unwrap()
  assert_eq(stopped.control_revision_and_stop(), Some((3L, true)))
  assert_true(stopped_wire.contains("\"status\":\"needs_reconciliation\""))
  assert_true(stopped_wire.contains("\"kind\":\"reconcile_run\""))
  assert_true(stopped_wire.contains("\"reason\":\"not_published\""))
  assert_true(stopped_wire.contains("\"result_available\":false"))
  assert_true(
    @run_publication.issue_effect_free_unpublished_run_state_wire(
      "run-unknown",
      "2026-09-27T00:00:00.000Z",
      ["answer"],
      false,
      false,
      8192,
      128,
      16,
      execution_unknown=true,
    )
    is Err(_),
  )
  assert_true(
    @run_publication.issue_effect_free_unpublished_run_state_wire(
      "run-unknown",
      "2026-09-27T00:00:00.000Z",
      ["answer"],
      true,
      false,
      8192,
      128,
      16,
      execution_unknown=true,
      observed_terminal_outcome=Some(Failed),
    )
    is Err(_),
  )
}

///|
test "post-dispatch Values failure and cancellation expose only the observed physical stop" {
  let cases : Array[
    (@run_publication.RunOutcomeStatus?, Bool, Bool, String, String),
  ] = [
    (None, false, false, "needs_reconciliation", "unknown"),
    (Some(Failed), false, true, "failed", "confirmed"),
    (Some(Cancelled), true, true, "cancelled", "confirmed"),
  ]
  for item in cases {
    let (terminal, requested, closed, status, stop) = item
    let original = @run_publication.issue_effect_free_unpublished_run_state_wire(
      "values-finalization",
      "2026-12-27T00:00:00.000Z",
      ["r0"],
      true,
      false,
      8192,
      128,
      16,
      observed_terminal_outcome=terminal,
      execution_unknown=terminal is None,
    ).unwrap()
    let observation = @run_publication.prepare_run_state_observation(
      original,
      "values-finalization",
      2L,
      8192,
      128,
      16,
      control=Some({
        revision: 2,
        cancellation_requested: requested,
        physically_unstarted: false,
        pre_dispatch_failure_confirmed: false,
        physical_close_confirmed: closed,
      }),
    ).unwrap()
    guard @moonjson.parse(observation.wire(2L).unwrap()) is Object(state) &&
      state.get("control") is Some(Object(control)) else {
      fail("missing Run control")
    }
    assert_eq(state.get("status"), Some(Json::string(status)))
    assert_eq(state.get("result_available"), Some(Json::boolean(false)))
    assert_eq(control.get("physical_stop"), Some(Json::string(stop)))
    assert_eq(
      control.get("cancellation_requested"),
      Some(Json::boolean(requested)),
    )
  }
}
