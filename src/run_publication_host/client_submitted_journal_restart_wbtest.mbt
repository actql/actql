///|
test "restart verifier requires the exact original link" {
  let plain = append_original_record()
  let fresh = plain.reference
  let previous = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(fresh),
    "unresolved-submission",
  ).unwrap()
  let acknowledgement = "possible_prior_execution_and_effects"
  let original = prepare_client_submitted_journal_restart(
    previous,
    fresh,
    "operator",
    client_submitted_intent_cid(plain.intent),
    acknowledgement,
  ).unwrap()
  let body = client_submitted_journal_restart_body(original).unwrap()
  let row = inventory_row(fresh.request_id, body)
  let linked = decode_client_submitted_journal_row(
    client_submitted_intent_journal_row_body(
      fresh.wire,
      plain.intent,
      restart_cid=Some(client_submitted_journal_restart_cid(body)),
    ).unwrap(),
  ).unwrap()

  assert_true(verify_client_submitted_journal_restart(plain, None) is Ok(None))
  let restored = verify_client_submitted_journal_restart(linked, Some(row))
    .unwrap()
    .unwrap()
  assert_eq(restored.public_history(), (previous.wire, acknowledgement))
  assert_eq(restored.actor, "operator")
  assert_true(
    verify_client_submitted_journal_restart(linked, None) is Err(CustodyLost),
  )
  assert_true(
    verify_client_submitted_journal_restart(plain, Some(row))
    is Err(CustodyLost),
  )

  let changed = client_submitted_journal_restart_body({
    ..original,
    actor: "opErator",
  }).unwrap()
  assert_eq(changed.length(), body.length())
  assert_not_eq(changed, body)
  for
    altered in [
      { ..row, body: changed, },
      { ..row, revision: 1L, },
      { ..row, key: previous.request_id, },
    ] {
    assert_true(
      verify_client_submitted_journal_restart(linked, Some(altered))
      is Err(CustodyLost),
    )
  }
}

///|
test "retirement releases only the expired failed preparation and cannot reopen its submission" {
  let { reference, intent, .. } = append_original_record()
  let epoch = client_submission_reference_record_epoch(reference)
  let authority = inventory_row("authority", epoch_authority_fixture_body("0"))
  let custody = admit_client_submission_epoch_custody(authority.body).unwrap()
  let clock = ms => {
    select_client_node_submission_epoch_clock(custody, epoch, ms, None).unwrap()
  }
  let issued = inventory_row("issued", b"1", revision=7L)
  let usage = inventory_row(
    "retained",
    @utf8.encode(
      "1:" + @utf8.encode(saved_submission_intent).length().to_string(),
    ),
    revision=7L,
  )
  let failed = client_submitted_intent_journal_row_body(
    reference.wire,
    intent,
    preparation_problem=Some(("ClientProgramInvalidInput", "invalid_input")),
  ).unwrap()
  let updates : Array[(String, ClientJournalPhysicalRow)] = []
  let removals = []
  fn retire(ms, body, revision, has_run) {
    let prior = inventory_row(append_request_id, body, revision=1L)
    stage_client_node_submission_retirement(
      clock(ms),
      reference,
      revision,
      authority,
      1024,
      (table, key, _) => {
        match (table, key) {
          ("client_submitted_intent_custody", "issued") => Ok(Some(issued))
          ("client_submitted_intent_usage", "retained") => Ok(Some(usage))
          ("client_submitted_intent_retirement", "retired") => Ok(None)
          ("client_submitted_intents", id) if id == append_request_id =>
            Ok(Some(prior))
          ("client_runs", id) =>
            Ok(
              if has_run {
                Some(inventory_row(id, b"occupied"))
              } else {
                None
              },
            )
          _ => Err("unexpected read")
        }
      },
      _ => Ok(()),
      (table, key, expected, bytes) => {
        let next = expected.map(value => value + 1L).unwrap_or(0L)
        updates.push((table, inventory_row(key, bytes, revision=next)))
        true
      },
      (table, key, revision, bytes) => {
        removals.push((table, key, revision, bytes))
        true
      },
      "custody",
    )
  }
  assert_true(retire(1200L, failed, 1L, false) is Err("custody"))
  assert_true(retire(2000L, failed, 0L, false) is Err("custody"))
  assert_true(retire(2000L, failed, 1L, true) is Err("custody"))
  for body in [saved_submission_preparing, saved_submission_ready] {
    assert_true(retire(2000L, @utf8.encode(body), 1L, false) is Err("custody"))
  }
  assert_true(updates.is_empty() && removals.is_empty())
  assert_true(retire(2000L, failed, 1L, false).unwrap())
  assert_eq(removals, [
    ("client_submitted_intents", append_request_id, 1L, failed),
  ])
  let read = (table, key) => inventory_read(updates, table, key)
  let observed = read("client_submitted_intent_custody", "issued")
    .unwrap()
    .unwrap()
  assert_eq((observed.revision, observed.body), (8L, b"1"))
  let usage = read("client_submitted_intent_usage", "retained")
    .unwrap()
    .unwrap()
  assert_eq((usage.revision, usage.body), (8L, b"0:0"))
  let retired = read("client_submitted_intent_retirement", "retired")
    .unwrap()
    .unwrap()
  assert_eq((retired.revision, retired.body), (0L, b"1"))
  assert_true(
    prepare_client_submitted_journal_append(
      reference,
      intent,
      @request_scope.Expired,
      1024,
      (_, _) => Err("unexpected inventory scan"),
      read,
      _ => Err("unexpected submission"),
      _ => Err("unexpected Run"),
      "custody",
      usage=Some(() => Ok(Some(usage))),
      retired=Some(retired),
    )
    is Err(EpochRejected(@request_scope.Expired)),
  )
}
