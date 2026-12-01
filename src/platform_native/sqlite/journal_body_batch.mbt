///|
/// One physical point selector and the caller-funded bound on its body.
pub(all) struct NativeJournalBatchTarget {
  namespace_name : String
  key : String
  max_body_bytes : Int64
}

///|
/// Previously observed original bytes. These guards are bound into the same
/// statement before it can return a body.
pub(all) struct NativeJournalBatchGuard {
  namespace_name : String
  key : String
  revision : Int64
  body : Bytes
}

///|
pub(all) enum NativeJournalBatchResult {
  NativeJournalBatchRows(Array[Result[NativeJournalValue?, NativeSqliteIssue]])
  NativeJournalBatchResponseTooSmall(Int64)
  NativeJournalBatchExactRowsChanged
}
