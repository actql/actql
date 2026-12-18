///|
test "Effect response confirmation only observes the original unacknowledged attempt" {
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: [
      {
        target: { namespace_name: "client_effect_response_bytes", key: "r", },
        expected_revision: None,
        body: b"response",
      },
    ],
    exact_replacement: Some({
      original: {
        namespace_name: "client_effect_custody",
        row: { key: "w", revision: 1L, body: b"before", },
      },
      revision: 2L,
      body: b"witness",
    }),
  }
  let lost : ClientJournalCommitObservation[Unit, String, Unit, String] = OutcomeUnknown(
    Some("original attempt"),
    None,
  )
  let other_outcomes : Array[
    ClientJournalCommitObservation[Unit, String, Unit, String],
  ] = [
    Committed(None),
    Conflict("conflict"),
    DefinitelyNotCommitted("rolled back"),
    Unavailable("no Write"),
    OutcomeUnknown(None, None),
  ]
  for outcome in other_outcomes {
    assert_true(
      client_effect_response_commit_reobservation(outcome, Some(plan)) is None,
    )
  }
  assert_true(client_effect_response_commit_reobservation(lost, None) is None)
  let (attempt, original) = client_effect_response_commit_reobservation(
    lost,
    Some(plan),
  ).unwrap()
  assert_eq(attempt, "original attempt")
  assert_true(physical_equal(original.mutations, plan.mutations))
  assert_true(
    original.matches_successor((table_name, key, revision, body) => {
      match (table_name, key, revision) {
        ("client_effect_response_bytes", "r", 0L) => body == b"response"
        ("client_effect_custody", "w", 2L) => body == b"witness"
        _ => false
      }
    }),
  )
  assert_false(
    original.matches_successor((table_name, key, revision, body) => {
      (table_name, key, revision, body) ==
      ("client_effect_response_bytes", "r", 0L, b"response")
    }),
  )
}

///|
test "Effect response confirmation requires an exact match and a returned Read" {
  assert_true(
    finish_client_effect_response_commit_observation(Ok(true), "unconfirmed")
    is Ok(_),
  )
  assert_eq(
    finish_client_effect_response_commit_observation(Ok(false), "unconfirmed"),
    Err("unconfirmed"),
  )
  assert_eq(
    finish_client_effect_response_commit_observation(
      Err("Read return failed"),
      "unconfirmed",
    ),
    Err("Read return failed"),
  )
}
