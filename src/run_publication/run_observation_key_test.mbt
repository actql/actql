///|
test "Run observation key preserves each independent Owner fact" {
  let facts : Array[(Bool?, Bool?, String)] = [
    (None, None, "?;?"),
    (None, Some(false), "?;0"),
    (None, Some(true), "?;1"),
    (Some(false), None, "0;?"),
    (Some(false), Some(false), "0;0"),
    (Some(false), Some(true), "0;1"),
    (Some(true), None, "1;?"),
    (Some(true), Some(false), "1;0"),
    (Some(true), Some(true), "1;1"),
  ]
  for fact in facts {
    let (cleanup, stopped, suffix) = fact
    assert_eq(
      @run_publication.run_observation_key("running", 7L, cleanup, stopped),
      Some("running;7;" + suffix),
    )
  }
  assert_eq(
    @run_publication.run_observation_key("succeeded", 7L, Some(true), None),
    Some("succeeded;7;1;?"),
  )
  assert_eq(
    @run_publication.run_observation_key(
      "succeeded",
      7L,
      Some(false),
      Some(true),
    ),
    Some("succeeded;7;0;1"),
  )
  assert_eq(
    @run_publication.run_observation_key(
      "succeeded",
      8L,
      Some(false),
      Some(true),
    ),
    Some("succeeded;8;0;1"),
  )
  assert_eq(
    @run_publication.run_observation_key(
      "needs_reconciliation",
      0L,
      None,
      Some(false),
    ),
    Some("needs_reconciliation;0;?;0"),
  )
}

///|
test "Run Owner observations keep their outcome and distinguish confirmed stop" {
  let outcomes : Array[(@run_publication.RunOutcomeStatus, String)] = [
    (Preparing, "preparing"),
    (Running, "running"),
    (WaitingCheckpoint, "waiting_checkpoint"),
    (Resuming, "resuming"),
    (NeedsReconciliation, "needs_reconciliation"),
    (Succeeded, "succeeded"),
    (Failed, "failed"),
    (Cancelled, "cancelled"),
  ]
  for outcome in outcomes {
    let (status, name) = outcome
    let observation : @run_publication.RunOwnerObservation = {
      status,
      revision: 7L,
      physical_stop_confirmed: false,
    }
    assert_eq(observation.key(), Some(name + ";7;?;?"))
    assert_eq(
      { ..observation, physical_stop_confirmed: true, }.key(),
      Some(name + ";7;?;1"),
    )
  }
}

///|
test "Run observation key rejects unknown outcome and inexact revision" {
  assert_eq(
    @run_publication.run_observation_key("unknown", 0L, None, None),
    None,
  )
  assert_eq(
    @run_publication.run_observation_key("Running", 0L, None, None),
    None,
  )
  assert_eq(
    @run_publication.run_observation_key("running", -1L, None, None),
    None,
  )
  assert_eq(
    @run_publication.run_observation_key(
      "running",
      9007199254740992L,
      None,
      None,
    ),
    None,
  )
  assert_eq(
    @run_publication.run_observation_key(
      "cancelled",
      9007199254740991L,
      Some(false),
      Some(true),
    ),
    Some("cancelled;9007199254740991;0;1"),
  )
}
