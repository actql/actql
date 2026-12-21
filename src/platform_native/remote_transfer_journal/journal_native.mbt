///|
struct NativeRemoteTransferJournalOpenFailure {
  original_issue : NativeRemoteTransferJournalIssue
  mut database : @sqlite.NativeSqliteOpenFailure?
}

///|
pub fn NativeRemoteTransferJournalOpenFailure::issue(
  self : NativeRemoteTransferJournalOpenFailure,
) -> NativeRemoteTransferJournalIssue {
  self.original_issue
}

///|
pub fn NativeRemoteTransferJournalOpenFailure::retry_cleanup(
  self : NativeRemoteTransferJournalOpenFailure,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  guard self.database is Some(original) else { return Ok(()) }
  match original.retry_cleanup() {
    Ok(_) => {
      self.database = None
      Ok(())
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn open_journal(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalIssue] {
  match
    open_journal_with_custody(
      library,
      path,
      max_record_bytes,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
      max_destination_readers~,
    ) {
    Ok(value) => Ok(value)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only API has no pending-custody return port. New bounded
      // caller composition uses the explicit entrance; this is not funding.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn open_journal_with_custody(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalOpenError] {
  if max_record_bytes < 0L ||
    !transfer_journal_limits_valid(
      max_chunks, max_manifest_bytes, max_referenced_bytes, max_destination_readers,
    ) {
    return Err(RefusedBeforeAcquisition(Protocol(@transfer.InvalidTransfer)))
  }
  match library.open_database_with_custody(path, max_record_bytes) {
    Ok(database) =>
      Ok(
        make_transfer_journal(
          database, true, max_chunks, max_manifest_bytes, max_referenced_bytes, max_destination_readers,
        ),
      )
    Err(original) =>
      Err(
        CleanupRequired({
          original_issue: Physical(original.issue()),
          database: Some(original),
        }),
      )
  }
}
