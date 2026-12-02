///|
test "fresh Journal counters select the same typed first writes" {
  let groups : Array[ClientJournalGenesisCounters] = [
    Run,
    SubmittedIntent,
    SubmittedName,
  ]
  let actual : Array[(String, String, Int64?, Bytes)] = []
  for group in groups {
    for write in client_journal_genesis_counter_writes(group) {
      actual.push(
        (
          write.target.namespace_name,
          write.target.key,
          write.expected_revision,
          write.body,
        ),
      )
    }
  }
  assert_eq(actual, [
    ("client_cancel_custody", "issued", None, b"0"),
    ("client_run_custody", "issued", None, b"0"),
    ("client_submitted_intent_usage", "retained", None, b"0:0"),
    ("client_submitted_intent_custody", "issued", None, b"0"),
    ("client_submission_name_custody", "issued", None, b"0"),
    ("client_submission_name_custody", "retained", None, b"0"),
  ])
}

///|
test "fresh Journal writes bind one canonical epoch and six counters" {
  let key = Bytes::make(32, 0)
  let writes = client_journal_genesis_initial_writes(key).unwrap()
  assert_eq(writes.length(), 7)
  assert_eq(
    (writes[0].target.namespace_name, writes[0].target.key),
    ("client_submission_epoch", "authority"),
  )
  assert_eq(writes[0].expected_revision, None)
  let epoch = admit_client_submission_epoch_custody(writes[0].body).unwrap()
  assert_eq(client_submission_epoch_custody_originals(epoch), (key, 0L))
  assert_true(
    client_journal_genesis_initial_writes(Bytes::make(31, 0)) is Err(Encoding),
  )
  assert_true(
    client_journal_genesis_initial_writes(Bytes::make(33, 0)) is Err(Encoding),
  )
}
