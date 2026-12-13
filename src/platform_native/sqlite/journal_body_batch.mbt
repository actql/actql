///|
/// One physical point selector and the caller-funded bound on its body.
pub type NativeJournalBatchTarget = @batch.Target

///|
/// Previously observed original bytes. These guards are bound into the same
/// statement before it can return a body.
pub type NativeJournalBatchGuard = @batch.ExactRow

///|
pub(all) enum NativeJournalBatchResult {
  NativeJournalBatchRows(Array[Result[NativeJournalValue?, NativeSqliteIssue]])
  NativeJournalBatchResponseTooSmall(Int64)
  NativeJournalBatchExactRowsChanged
}
