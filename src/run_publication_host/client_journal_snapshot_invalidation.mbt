///|
/// The original Journal facts to retire before a physical mutation or fence.
pub(all) enum ClientJournalSnapshotInvalidation {
  ReadFence
  ReadEvidenceRows
  EpochCustodyRow
  InstallationRows
  AdoptionRow
  SubmissionRows
  RunRows
  UnobservedRows
}

///|
/// Keep the selection in the Journal. Its adapter still retires the actual
/// original Read, account material and row observations in their owner.
pub fn client_journal_snapshot_invalidation(
  mutated_namespace : String?,
) -> ClientJournalSnapshotInvalidation {
  match mutated_namespace {
    None => ReadFence
    Some("client_local_read_evidence" | "client_local_read_custody") =>
      ReadEvidenceRows
    Some("client_submission_epoch") => EpochCustodyRow
    Some(
      "client_local_settings"
      | "client_local_installation_originals"
      | "client_local_installation_custody",
    ) => InstallationRows
    Some("client_local_adoption") => AdoptionRow
    Some("client_submitted_intents" | "client_submitted_intent_custody") =>
      SubmissionRows
    Some(
      "client_runs"
      | "client_effect_custody"
      | "client_effect_ledger_entries"
      | "client_task_run_materials",
    ) => RunRows
    Some(_) => UnobservedRows
  }
}
