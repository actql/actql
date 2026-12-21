///|
type NativeRemoteJournalOpenFailure

///|
pub fn NativeRemoteJournalOpenFailure::issue(
  _self : NativeRemoteJournalOpenFailure,
) -> NativeRemoteJournalIssue {
  UnsupportedTarget
}

///|
pub fn NativeRemoteJournalOpenFailure::retry_cleanup(
  _self : NativeRemoteJournalOpenFailure,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
type CoordinatorJournal

///|
type CoordinatorInitializationCleanup

///|
pub fn prepare_sqlite_journal_source_inspection(
  _path : String,
  _max_record_bytes : Int64,
  _max_snapshot_bytes : Int64,
) -> Result[CoordinatorInitializationCleanup, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn prepare_sqlite_publication_source_inspection(
  _original : @sqlite.NativeStoreOperationOriginal,
  _library : @sqlite.Library,
  _path : String,
  _ownership : @filesystem.NativeFileOwnership,
  _max_record_bytes : Int64,
  _max_snapshot_bytes : Int64,
) -> Result[CoordinatorInitializationCleanup, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn prepare_sqlite_source_inspection(
  _path : String,
  _max_record_bytes : Int64,
  _max_snapshot_bytes : Int64,
) -> Result[CoordinatorInitializationCleanup, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::open_database(
  _self : CoordinatorInitializationCleanup,
  _library : @sqlite.Library,
) -> Result[@sqlite.Database?, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::validate_publication_in_original(
  _self : CoordinatorInitializationCleanup,
  _library : @sqlite.Library,
  _original : @sqlite.NativeStoreOperationOriginal,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::retry_publication_in_original(
  _self : CoordinatorInitializationCleanup,
  _original : @sqlite.NativeStoreOperationOriginal,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::validate_source(
  _self : CoordinatorInitializationCleanup,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::close_database(
  _self : CoordinatorInitializationCleanup,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::close_snapshot(
  _self : CoordinatorInitializationCleanup,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[T] inspect_sqlite_source(
  _library : @sqlite.Library,
  _path : String,
  _max_record_bytes : Int64,
  _max_snapshot_bytes : Int64,
  _inspect : (@sqlite.Database?) -> Result[T, NativeRemoteJournalIssue],
) -> Result[T, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorInitializationCleanup::pending(
  _self : CoordinatorInitializationCleanup,
) -> Bool {
  false
}

///|
pub fn CoordinatorInitializationCleanup::retry(
  _self : CoordinatorInitializationCleanup,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_journal(
  _library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  control : @remote.SiteDispatchJournal,
) -> Result[Journal, NativeRemoteJournalIssue] {
  ignore(path)
  ignore(max_record_bytes)
  ignore(control)
  Err(UnsupportedTarget)
}

///|
pub fn open_coordinator_journal(
  _library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  control : @remote.CoordinatorDispatchJournal,
) -> Result[CoordinatorJournal, NativeRemoteJournalIssue] {
  ignore(path)
  ignore(max_record_bytes)
  ignore(control)
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::accept(
  _self : CoordinatorJournal,
  _request : @remote.DispatchRequest,
  delivery~ : String? = None,
) -> Result[
  (@remote.DispatchAcceptance, @remote.CoordinatorDispatchIntentRecord),
  NativeRemoteJournalIssue,
] {
  ignore(delivery)
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::read_dispatch_delivery(
  _self : CoordinatorJournal,
  _request : @remote.DispatchRequest,
) -> Result[(String, String), NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::require(
  _self : CoordinatorJournal,
  _request : @remote.DispatchRequest,
) -> Result[@remote.CoordinatorDispatchIntentRecord, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::commit_transition(
  _self : CoordinatorJournal,
  transition : @remote.CoordinatorDispatchTransition,
  evidence~ : @remote.RemoteExecutionEvidence? = None,
  subject~ : @remote.RemoteManagedOutputSubject? = None,
  measurement~ : @remote.RemoteManagedOutputMeasurement? = None,
  source_observation~ : @remote.RemoteSourceObservation? = None,
) -> Result[Unit, NativeRemoteJournalIssue] {
  ignore(transition)
  ignore(evidence)
  ignore(subject)
  ignore(measurement)
  ignore(source_observation)
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::recover_after(
  _self : CoordinatorJournal,
  after_key : String,
) -> Result[RecoveredCoordinatorDispatch?, NativeRemoteJournalIssue] {
  ignore(after_key)
  Err(UnsupportedTarget)
}

///|
pub fn CoordinatorJournal::close(_self : CoordinatorJournal) -> Bool {
  false
}

///|
#warnings("-unused_value")
fn retain_native_import() -> Unit {
  ignore(@utf8.decode_lossy(b""))
}

///|
pub fn CoordinatorJournal::close_checked(
  _self : CoordinatorJournal,
) -> Result[Unit, NativeRemoteJournalIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_journal_with_custody(
  _library : @sqlite.Library,
  _path : String,
  _max_record_bytes : Int64,
  _control : @remote.SiteDispatchJournal,
  existing_binding_only~ : Bool = false,
) -> Result[Journal, NativeRemoteJournalOpenError] {
  ignore(existing_binding_only)
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}
