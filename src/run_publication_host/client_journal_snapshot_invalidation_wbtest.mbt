///|
test "Journal snapshot retirement follows exact mutation roles and the read fence" {
  assert_true(client_journal_snapshot_invalidation(None) is ReadFence)
  for
    namespace_name in [
      "client_local_read_evidence", "client_local_read_custody",
    ] {
    assert_true(
      client_journal_snapshot_invalidation(Some(namespace_name))
      is ReadEvidenceRows,
    )
  }
  assert_true(
    client_journal_snapshot_invalidation(Some("client_submission_epoch"))
    is EpochCustodyRow,
  )
  for
    namespace_name in [
      "client_local_settings", "client_local_installation_originals", "client_local_installation_custody",
    ] {
    assert_true(
      client_journal_snapshot_invalidation(Some(namespace_name))
      is InstallationRows,
    )
  }
  assert_true(
    client_journal_snapshot_invalidation(Some("client_local_adoption"))
    is AdoptionRow,
  )
  for
    namespace_name in [
      "client_submitted_intents", "client_submitted_intent_custody",
    ] {
    assert_true(
      client_journal_snapshot_invalidation(Some(namespace_name))
      is SubmissionRows,
    )
  }
  for
    namespace_name in [
      "client_runs", "client_effect_custody", "client_effect_ledger_entries", "client_task_run_materials",
    ] {
    assert_true(
      client_journal_snapshot_invalidation(Some(namespace_name)) is RunRows,
    )
  }
  assert_true(
    client_journal_snapshot_invalidation(Some("client_runs_unknown"))
    is UnobservedRows,
  )
}
