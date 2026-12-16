///|
fn Database::legacy_read_original_journal_batch(
  _self : Database,
  _targets : Array[NativeJournalBatchTarget],
  _guards : Array[NativeJournalBatchGuard],
  _maximum : Int64,
  _base_bytes : Int64,
  _slot_bytes : Int64,
) -> Result[NativeJournalBatchResult, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}
