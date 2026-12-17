///|
type Library

///|
pub fn command_domain_necessary_bytes(
  _domain_bytes : Int64,
  _heap_bytes : Int64,
) -> Int64? {
  None
}

///|
priv struct LegacyDatabase {
  unsupported : Unit
}

///|
fn legacy_sqlite_original(
  _legacy : LegacyDatabase,
) -> @legacy_handle.LegacyDatabase? {
  None
}

///|
let legacy_submission_name_install : ((LegacyDatabase) -> Bool)? = None

///|
let legacy_submission_name_schema : ((LegacyDatabase) -> Int32)? = None

///|
let legacy_submission_name_census : ((LegacyDatabase) -> Int64)? = None

///|
fn Database::legacy_client_run_definition_schema(
  _self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_install_client_run_definition_schema(
  _self : Database,
  _max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::open_inspection_database(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Database {
  Legacy({ unsupported: (), })
}

///|
pub fn Library::open_journal_inspection_database(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Database {
  Legacy({ unsupported: (), })
}

///|
pub fn Database::inspection_status(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Legacy(original) {
    ignore(original.unsupported)
  }
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_close_checked(
  _self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn load_library(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeSqliteIssue] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(InvalidLimit)
  }
  Err(UnsupportedTarget)
}

///|
pub fn load_current_component_with_custody(
  _path : String,
  heap_bytes : Int64,
  diagnostic_ceiling : Int32,
  command_member~ : @filesystem.NativeObservedComponentMember? = None,
) -> Result[Library, NativeSqliteLibraryLoadError] {
  ignore(command_member)
  if heap_bytes < 4096L || heap_bytes > 2147483647L || diagnostic_ceiling <= 0 {
    return Err(RefusedBeforeAcquisition(InvalidLimit))
  }
  ignore(command_member)
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Library::close_checked(
  _self : Library,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::version(_self : Library) -> String {
  ""
}

///|
pub fn Library::diagnostic_ceiling(_self : Library) -> Int32? {
  None
}

///|
pub fn Database::diagnostic_ceiling(_self : Database) -> Int32? {
  None
}

///|
pub fn Database::current_component_matches_heap(
  _self : Database,
  _expected_heap_bytes : Int64,
) -> Bool {
  false
}

///|
pub fn Library::open_database(
  _self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  ignore(path)
  ignore(max_body_bytes)
  Err(UnsupportedTarget)
}

///|
pub fn Library::open_database_with_custody(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::open_existing_database(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::open_existing_database_with_custody(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::initialize_owned_database(
  _self : Library,
  _path : String,
  _ownership : @filesystem.NativeFileOwnership,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::initialize_owned_database_with_custody(
  _self : Library,
  _path : String,
  _ownership : @filesystem.NativeFileOwnership,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::open_existing_journal_database_with_custody(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::initialize_owned_journal_database_with_custody(
  _self : Library,
  _path : String,
  _ownership : @filesystem.NativeFileOwnership,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::open_owned_shared_journal_with_custody(
  _self : Library,
  _path : String,
  _ownership : @filesystem.NativeFileOwnership,
  _max_body_bytes : Int64,
  _shared_wal_bytes : Int64,
  existing~ : Bool,
) -> Result[Database, NativeSqliteOpenFailure] {
  ignore(existing)
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
fn Database::legacy_initialize_local_journal_catalog(
  _self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_read_local_journal_catalog(
  _self : Database,
) -> Result[Int64, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::initialize_local_publication_catalog(
  _self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::read_local_publication_catalog(
  _self : Database,
) -> Result[Int64, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::inspect_local_publication_catalog(
  _self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_match_local_journal_singleton(
  _self : Database,
  _namespace_name : String,
  _key : String,
  _revision : Int64,
  _body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_transaction_step(
  _self : Database,
  step : NativeSqliteTransactionStep,
) -> Result[Unit, NativeSqliteTransactionFailure] {
  Err({ step, reply: SqlNotIssued, issue: UnsupportedTarget, })
}

///|
fn Database::legacy_observe_transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> NativeSqliteTransactionObservation {
  { result: self.transaction_step(step), state: None, }
}

///|
fn Database::legacy_transaction_state(
  _self : Database,
) -> Result[NativeSqliteTransactionState, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_read_data_version(
  _self : Database,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_fence_transactions(_self : Database) -> Unit {
  ()
}

///|
fn Database::legacy_transaction_fenced(_self : Database) -> Bool {
  true
}

///|
fn Database::legacy_apply_key_capacity_growth(
  _self : Database,
  _scope : String,
  _key : String,
  _previous : NativeCapacityUsage,
  _next : (Int64, Int64),
  _valid_limits : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_lookup_claim_ordinal(
  _self : Database,
  _scope : String,
  _key : String,
) -> Result[Int64?, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_capacity_usage(
  _self : Database,
  _scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_close(_self : Database) -> Unit {

}

///|
#warnings("-unused_value")
fn retain_native_import() -> Unit {
  ignore(@utf8.encode(""))
}

///|
fn Database::legacy_read_capacity(
  _self : Database,
  _scope : String,
  _key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_client_read_evidence_schema(
  _self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_install_client_read_evidence_schema(
  _self : Database,
  _max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_client_read_evidence_usage(
  _self : Database,
  _request_wire : String,
  _max_entries : Int64,
  _max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_publication_read_evidence_scope_usage(
  _self : Database,
  _scope_cid : String,
  _max_entries : Int64,
  _max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_database_usage(
  _self : Database,
) -> Result[NativeDatabaseUsage, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::open_local_store_database_with_custody(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
pub fn Library::open_existing_local_store_database_with_custody(
  _self : Library,
  _path : String,
  _max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  Err({ original_issue: UnsupportedTarget, database: None, })
}

///|
fn Database::legacy_retained_data_current(
  _self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_client_run_definition_key(
  _self : Database,
  _definition_cid : String,
) -> Result[String?, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn legacy_original_transaction_fenced(_legacy : LegacyDatabase) -> Bool {
  false
}

///|
fn Database::legacy_read_point(
  _self : Database,
  _scope : String,
  _key : String,
  _read : @batch.PointRead,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_read_point_value(
  _self : Database,
  _scope : String,
  _key : String,
  _read : @batch.PointRead,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_scan_record(
  _self : Database,
  _scope : String,
  _after_key : String,
  _expected_key : String?,
  _scan : @batch.Scan,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_scan_entry(
  _self : Database,
  _scope : String,
  _after_key : String,
  _expected_key : String?,
  _scan : @batch.Scan,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_reserve_capacity_transaction(
  _self : Database,
  _scope : String,
  _key : String,
  _reserved_bytes : Int64,
  _reserved_objects : Int64,
  _max_bytes : Int64,
  _max_objects : Int64,
  _caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_release_capacity_transaction(
  _self : Database,
  _scope : String,
  _key : String,
  _reserved_bytes : Int64,
  _reserved_objects : Int64,
  _caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_claim_ordinal_owned(
  _self : Database,
  _scope : String,
  _key : String,
  _max_claims : Int64,
  _caller_transaction : Bool,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn Database::legacy_write_record(
  _self : Database,
  _namespace_name : String,
  _key : String,
  _body : Bytes,
  _mutation : @batch.RecordMutation,
  _extent : Int64?,
) -> Result[Int64, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}
