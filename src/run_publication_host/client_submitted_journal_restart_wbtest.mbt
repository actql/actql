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
