///|
type NativeRemoteTransferJournalOpenFailure

///|
pub fn NativeRemoteTransferJournalOpenFailure::issue(
  _self : NativeRemoteTransferJournalOpenFailure,
) -> NativeRemoteTransferJournalIssue {
  UnsupportedTarget
}

///|
pub fn NativeRemoteTransferJournalOpenFailure::retry_cleanup(
  _self : NativeRemoteTransferJournalOpenFailure,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_journal(
  _library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalIssue] {
  ignore(path)
  ignore(max_record_bytes)
  ignore(max_chunks)
  ignore(max_manifest_bytes)
  ignore(max_referenced_bytes)
  ignore(max_destination_readers)
  Err(UnsupportedTarget)
}

///|
pub fn open_journal_with_custody(
  _library : @sqlite.Library,
  _path : String,
  _max_record_bytes : Int64,
  _max_chunks : Int32,
  _max_manifest_bytes : Int32,
  _max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalOpenError] {
  ignore(max_destination_readers)
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}
