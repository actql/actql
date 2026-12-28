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

///|
test "committed Effect read checks the archived locator, Run successor and remaining guard" {
  let run : ClientJournalPhysicalExactRow = {
    namespace_name: "client_runs",
    row: inventory_row("run", b"waiting", revision=10L),
  }
  let locator : ClientJournalPhysicalExactRow = {
    namespace_name: "client_checkpoint_id_index",
    row: inventory_row("checkpoint", b"active"),
  }
  let account : ClientJournalPhysicalExactRow = {
    namespace_name: "client_local_grant_accounting",
    row: inventory_row("account", b"current"),
  }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [run, locator, account],
    exact_replacement: Some({ original: run, revision: 11L, body: b"prepared", }),
    mutations: [
      {
        target: {
          namespace_name: locator.namespace_name,
          key: locator.row.key,
        },
        expected_revision: Some(locator.row.revision),
        body: b"archived",
      },
    ],
  }
  let records : Map[(String, String), (Int64, Bytes)] = Map([
    ((run.namespace_name, run.row.key), (11L, b"prepared")),
    ((locator.namespace_name, locator.row.key), (1L, b"archived")),
    ((account.namespace_name, account.row.key), (0L, b"current")),
  ])
  let matches = (table, key, revision, body) => {
    records.get((table, key)) == Some((revision, body))
  }
  assert_true(plan.matches_committed_state(matches))
  records[(locator.namespace_name, locator.row.key)] = (1L, b"foreign archive")
  assert_false(plan.matches_committed_state(matches))
  records[(locator.namespace_name, locator.row.key)] = (1L, b"archived")
  records[(account.namespace_name, account.row.key)] = (1L, b"changed")
  assert_false(plan.matches_committed_state(matches))
  records[(account.namespace_name, account.row.key)] = (0L, b"current")
  assert_false(
    { ..plan, guards: [{ ..locator, row: { ..locator.row, revision: 4L, }, }], }.matches_committed_state(
      matches,
    ),
  )
}
