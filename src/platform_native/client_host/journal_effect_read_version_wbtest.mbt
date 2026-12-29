///|
test "an acknowledged epoch advance preserves only the same Journal Effect read version" {
  let name = "effect-version-epoch-advance"
  let (path, remove) = prepare_test_pinned_journal_path(name)
  defer remove()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  defer database.close_checked().unwrap()
  initialize_test_pinned_journal_catalog(database)
  let (_, journal, authority, reference) = submitted_test_setup(name, open_database=_ =>
    database)
  defer authority.crypto.close_checked().unwrap()
  let operations = standalone_journal_access(database)
  let scope = "sha256:" + "a".repeat(64)
  let original = operations.reads.effect_version().unwrap().unwrap()
  let (_, unfiltered_before) = database.read_data_version().unwrap()
  let (admitted, version_after_epoch) = journal
    .transaction_with_reads(
      () => {
        authority
        .verify_epoch_in_journal_transaction(
          journal,
          reference.epoch,
          scope,
          true,
          1001.0,
          operations,
        )
        .map_err(issue => NativeClientRunJournalIssue::Epoch(issue))
        .bind(admitted => {
          operations.reads.effect_version().map(version => (admitted, version))
        })
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  assert_eq(admitted, @scope.Admissible)
  assert_eq(version_after_epoch, Some(original))
  let (_, unfiltered_after) = database.read_data_version().unwrap()
  assert_eq(unfiltered_after, unfiltered_before + 1L)

  let epoch = database.read("client_submission_epoch", "authority").unwrap()
  assert_true(
    database.compare_exchange(
      "client_submission_epoch",
      "authority",
      epoch.revision - 1L,
      epoch.body,
    )
    is Err(@sqlite.Collision),
  )
  let after_refusal = operations.reads.effect_version().unwrap().unwrap()
  assert_eq(after_refusal.0, original.0)
  assert_eq(after_refusal.1, original.1 + 1L)

  database.insert("client_effect_custody", "original-run", b"witness").unwrap()
  |> ignore
  let after_effect = operations.reads.effect_version().unwrap().unwrap()
  assert_eq(after_effect.0, after_refusal.0)
  assert_eq(after_effect.1, after_refusal.1 + 1L)

  let sibling = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  defer sibling.close_checked().unwrap()
  sibling
  .compare_exchange(
    "client_submission_epoch",
    "authority",
    epoch.revision,
    epoch.body,
  )
  .unwrap()
  |> ignore
  let after_sibling = operations.reads.effect_version().unwrap().unwrap()
  assert_true(after_sibling.0 != after_effect.0)
  assert_eq(after_sibling.1, after_effect.1)
}
