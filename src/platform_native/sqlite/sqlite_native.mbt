///|
type Library

///|
type LegacyDatabase

///|
enum Database {
  Legacy(LegacyDatabase)
  Pinned(PinnedJournal)
}

///|
fn Database::legacy_handle(self : Database) -> LegacyDatabase {
  match self {
    Legacy(handle) => handle
    Pinned(_) =>
      abort("the fixed Journal cannot use the legacy SQLite provider")
  }
}

///|
/// The original provider handle for Native fault fixtures.
pub fn Database::legacy_fixture_database(self : Database) -> LegacyDatabase {
  self.legacy_handle()
}

///|
#borrow(database)
extern "C" fn client_read_evidence_schema_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_client_read_evidence_schema"

///|
#borrow(database)
extern "C" fn client_read_evidence_install_ffi(
  database : LegacyDatabase,
  max_inspect_rows : Int64,
) -> Int32 = "actql_native_client_read_evidence_install"

///|
#borrow(database, request)
extern "C" fn client_read_evidence_usage_ffi(
  database : LegacyDatabase,
  request : Bytes,
  request_length : Int32,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Int32 = "actql_native_client_read_evidence_usage"

///|
/// Zero is absent and one is the exact supported physical index. Neither is
/// request admission, authority, available capacity or a transaction ACK.
pub fn Database::client_read_evidence_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_schema)(@host.ReadEvidenceSchema)
  }
  self.with_original_store_sql(false, fn() {
    match client_read_evidence_schema_ffi(self.legacy_handle()) {
      0 => Ok(0)
      1 => Ok(1)
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Explicit caller-owned maintenance transaction only. The complete table
/// work bound is separate from supplied memory and typed Journal admission.
pub fn Database::install_client_read_evidence_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    return Err(Physical("the combined Journal indexes belong to its catalog"))
  }
  if max_inspect_rows < 0L || max_inspect_rows > 536870912L {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(false, fn() {
    let code = client_read_evidence_install_ffi(
      self.legacy_handle(),
      max_inspect_rows,
    )
    if code == 0 {
      Ok(())
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
/// Bounded selected-request (entries, body bytes) in the same active caller
/// transaction. Copies no body and changes no reservation, row or transaction.
/// The coordinator admits the exact physical schema once at the relevant
/// operation entry; no intervening external callback or schema change is valid.
/// The exact request wire comes from its existing identity Owner; this lookup
/// does not authenticate it or infer a fresh holding from a missing index.
pub fn Database::client_read_evidence_usage(
  self : Database,
  request_wire : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_evidence_usage)(false, request_wire, {
      rows: max_entries,
      body_bytes: max_body_bytes,
    }).map(value => (value.rows, value.body_bytes))
  }
  let request = @utf8.encode(request_wire)
  if request.length() < 1 ||
    request.length() > 4096 ||
    max_entries < 0L ||
    max_entries > 64L ||
    max_body_bytes < 0L ||
    max_body_bytes > 65536L {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, fn() {
    let code = client_read_evidence_usage_ffi(
      self.legacy_handle(),
      request,
      request.length(),
      max_entries,
      max_body_bytes,
    )
    if code == 0 {
      Ok(
        (
          database_result_record_count_ffi(self.legacy_handle()),
          database_result_record_body_bytes_ffi(self.legacy_handle()),
        ),
      )
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
#borrow(database, scope)
extern "C" fn publication_read_evidence_scope_usage_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Int32 = "actql_native_publication_read_evidence_scope_usage"

///|
/// Count only extent metadata for the original logical Request scope inside
/// the current bound Publication Write. The caller chooses capacity and ACK.
pub fn Database::publication_read_evidence_scope_usage(
  self : Database,
  scope_cid : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_evidence_usage)(true, scope_cid, {
      rows: max_entries,
      body_bytes: max_body_bytes,
    }).map(value => (value.rows, value.body_bytes))
  }
  let scope = @utf8.encode(scope_cid)
  if scope.length() != 71 ||
    max_entries < 0L ||
    max_entries > 64L ||
    max_body_bytes < 0L ||
    max_body_bytes > 65536L {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(false, fn() {
    let code = publication_read_evidence_scope_usage_ffi(
      self.legacy_handle(),
      scope,
      scope.length(),
      max_entries,
      max_body_bytes,
    )
    if code == 0 {
      Ok(
        (
          database_result_record_count_ffi(self.legacy_handle()),
          database_result_record_body_bytes_ffi(self.legacy_handle()),
        ),
      )
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
#borrow(database)
extern "C" fn client_run_definition_schema_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_client_run_definition_schema"

///|
#borrow(database)
extern "C" fn client_run_definition_install_ffi(
  database : LegacyDatabase,
  max_inspect_rows : Int64,
) -> Int32 = "actql_native_client_run_definition_install"

///|
/// Inspect the physical Run-definition uniqueness format on this Database.
/// Zero is legacy absence; one is the exact supported index. Neither grants
/// authority, validates a Run body or acknowledges a transaction.
pub fn Database::client_run_definition_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.observe_schema)(@host.RunDefinitionSchema)
  }
  self.with_original_store_sql(false, fn() {
    match client_run_definition_schema_ffi(self.legacy_handle()) {
      0 => Ok(0)
      1 => Ok(1)
      _ => Err(Physical("Run definition index unavailable or unsupported"))
    }
  })
}

///|
/// Install only in the caller's existing transaction after its authorization
/// and row admission. The streaming whole-table work bound supplies no heap,
/// authority, durable quota or COMMIT acknowledgement.
pub fn Database::install_client_run_definition_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    return Err(Physical("the combined Journal indexes belong to its catalog"))
  }
  if max_inspect_rows < 0L || max_inspect_rows > 536870912L {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(false, fn() {
    match
      client_run_definition_install_ffi(self.legacy_handle(), max_inspect_rows) {
      0 => Ok(())
      code => Err(operation_issue(self, code))
    }
  })
}

///|
#borrow(database, definition)
extern "C" fn client_run_definition_key_ffi(
  database : LegacyDatabase,
  definition : Bytes,
  length : Int32,
) -> Int32 = "actql_native_client_run_definition_key"

///|
/// Bounded locator in this caller's existing transaction and already admitted
/// exact physical definition index. The Journal must read/authenticate the
/// target Run before classifying a collision. None authenticates no absence
/// outside this snapshot. No body, schema scan, mutation or ACK is produced.
pub fn Database::client_run_definition_key(
  self : Database,
  definition_cid : String,
) -> Result[String?, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(definition_cid)) else {
      return Err(InvalidName)
    }
    return (journal.connection.find_run_definition_key)(definition_cid)
  }
  let definition = @utf8.encode(definition_cid)
  if !valid_name(definition) {
    return Err(InvalidName)
  }
  self.with_original_store_sql(true, fn() {
    match
      client_run_definition_key_ffi(
        self.legacy_handle(),
        definition,
        definition.length(),
      ) {
      0 => {
        let bytes = database_result_key_ffi(self.legacy_handle())
        let key = @utf8.decode(bytes) catch { _ => return Err(InvalidName) }
        Ok(Some(key))
      }
      1 => Ok(None)
      code => Err(operation_issue(self, code))
    }
  })
}

///|
extern "C" fn command_domain_necessary_bytes_ffi(
  domain_bytes : Int64,
  heap_bytes : Int64,
) -> Int64 = "actql_native_sqlite_command_domain_necessary_bytes"

///|
/// Actual compiled control/context/receiver geometry, not a domain issuer or
/// a promise that every bounded Journal input fits the supplied facility.
pub fn command_domain_necessary_bytes(
  domain_bytes : Int64,
  heap_bytes : Int64,
) -> Int64? {
  let bytes = command_domain_necessary_bytes_ffi(domain_bytes, heap_bytes)
  if bytes > 0L {
    Some(bytes)
  } else {
    None
  }
}

///|
#borrow(path)
extern "C" fn load_library_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
) -> Library = "actql_native_sqlite_load_library"

///|
extern "C" fn selected_current_scope_ffi() -> Bool = "actql_native_sqlite_selected_current_scope"

///|
#borrow(path)
extern "C" fn load_current_component_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
  heap_bytes : Int64,
) -> Library = "actql_native_sqlite_load_current_component"

///|
#borrow(path, component)
extern "C" fn load_command_component_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
  heap_bytes : Int64,
  component : @filesystem.NativeObservedComponentMember,
) -> Library = "actql_native_sqlite_load_command_component"

///|
#borrow(library)
extern "C" fn library_acquired_ffi(library : Library) -> Bool = "actql_native_sqlite_library_acquired"

///|
#borrow(library)
extern "C" fn library_close_checked_ffi(library : Library) -> Bool = "actql_native_sqlite_library_close_checked"

///|
#borrow(library)
extern "C" fn library_ready_ffi(library : Library) -> Bool = "actql_native_sqlite_library_ready"

///|
#borrow(library)
extern "C" fn library_error_ffi(library : Library) -> Bytes = "actql_native_sqlite_library_error"

///|
#borrow(library)
extern "C" fn library_version_ffi(library : Library) -> Bytes = "actql_native_sqlite_library_version"

///|
#borrow(library)
extern "C" fn library_diagnostic_ceiling_ffi(library : Library) -> Int32 = "actql_native_sqlite_library_diagnostic_ceiling"

///|
#borrow(database)
extern "C" fn database_diagnostic_ceiling_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_sqlite_database_diagnostic_ceiling"

///|
#borrow(database)
extern "C" fn database_current_component_matches_heap_ffi(
  database : LegacyDatabase,
  expected_heap_bytes : Int64,
) -> Bool = "actql_native_sqlite_database_current_component_matches_heap"

///|
#borrow(library, path)
extern "C" fn open_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_database"

///|
#borrow(library, path)
extern "C" fn open_existing_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_existing_database"

///|
#borrow(library, path)
extern "C" fn initialize_owned_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  device : UInt64,
  inode : UInt64,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_initialize_owned_database"

///|
#borrow(library, path)
extern "C" fn open_local_store_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_local_store_database"

///|
#borrow(library, path)
extern "C" fn open_existing_local_store_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_existing_local_store_database"

///|
#borrow(library, path)
extern "C" fn open_existing_journal_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_existing_journal_database"

///|
#borrow(library, path)
extern "C" fn initialize_owned_journal_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  device : UInt64,
  inode : UInt64,
  max_body_bytes : Int64,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_initialize_owned_journal_database"

///|
#borrow(library, path)
extern "C" fn open_owned_shared_journal_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  device : UInt64,
  inode : UInt64,
  max_body_bytes : Int64,
  shared_wal_bytes : Int64,
  existing : Int32,
  busy_timeout_ms : Int32,
) -> LegacyDatabase = "actql_native_sqlite_open_owned_shared_journal"

///|
#borrow(database, namespace_name, key, body)
extern "C" fn match_local_journal_singleton_ffi(
  database : LegacyDatabase,
  namespace_name : Bytes,
  namespace_bytes : Int32,
  key : Bytes,
  key_bytes : Int32,
  revision : Int64,
  body : Bytes,
  body_bytes : Int32,
) -> Int32 = "actql_native_sqlite_match_local_journal_singleton"

///|
#borrow(library, path)
extern "C" fn open_inspection_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
) -> LegacyDatabase = "actql_native_sqlite_open_inspection_database"

///|
#borrow(library, path)
extern "C" fn open_journal_inspection_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  max_body_bytes : Int64,
) -> LegacyDatabase = "actql_native_sqlite_open_journal_inspection_database"

///|
#borrow(database)
extern "C" fn close_checked_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_close_checked"

///|
#borrow(database)
extern "C" fn inspection_schema_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_inspection_schema"

///|
#borrow(database)
extern "C" fn database_ready_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_database_ready"

///|
#borrow(database)
extern "C" fn database_error_ffi(database : LegacyDatabase) -> Bytes = "actql_native_sqlite_database_error"

///|
#borrow(database)
extern "C" fn database_begin_deferred_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_begin_deferred"

///|
#borrow(database)
extern "C" fn database_begin_immediate_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_begin_immediate"

///|
#borrow(database)
extern "C" fn database_transaction_state_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_sqlite_database_transaction_state"

///|
#borrow(database)
extern "C" fn database_commit_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_commit"

///|
#borrow(database)
extern "C" fn database_rollback_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_rollback"

///|
#borrow(database)
extern "C" fn database_fence_transactions_ffi(
  database : LegacyDatabase,
) -> Unit = "actql_native_sqlite_database_fence_transactions"

///|
#borrow(database)
extern "C" fn database_transaction_fenced_ffi(
  database : LegacyDatabase,
) -> Bool = "actql_native_sqlite_database_transaction_fenced"

///|
#borrow(database, scope, key)
extern "C" fn capacity_insert_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  bytes : Int64,
  objects : Int64,
) -> Int32 = "actql_native_sqlite_capacity_insert"

///|
#borrow(database, scope, key)
extern "C" fn capacity_write_key_growth_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  previous_bytes : Int64,
  previous_objects : Int64,
  next_bytes : Int64,
  next_objects : Int64,
  insert_initial : Bool,
) -> Int32 = "actql_native_sqlite_capacity_write_key_growth"

///|
#borrow(database, scope, key)
extern "C" fn capacity_delete_exact_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  bytes : Int64,
  objects : Int64,
) -> Int32 = "actql_native_sqlite_capacity_delete_exact"

///|
#borrow(database, scope)
extern "C" fn claim_tail_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
) -> Int32 = "actql_native_sqlite_claim_tail"

///|
#borrow(database, scope, key)
extern "C" fn claim_insert_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  ordinal : Int64,
) -> Int32 = "actql_native_sqlite_claim_insert"

///|
#borrow(database)
extern "C" fn capacity_ready_ffi(
  database : LegacyDatabase,
  caller_claim : Bool,
) -> Int32 = "actql_native_sqlite_capacity_ready"

///|
#borrow(database)
extern "C" fn capacity_prepare_commit_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_capacity_prepare_commit"

///|
#borrow(database)
extern "C" fn capacity_commit_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_capacity_commit"

///|
#borrow(database)
extern "C" fn capacity_rollback_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_capacity_rollback"

///|
#borrow(database)
extern "C" fn capacity_fence_ffi(
  database : LegacyDatabase,
  committing : Bool,
  primary : Int32,
  rollback : Int32,
  state : Int32,
) -> Unit = "actql_native_sqlite_capacity_fence"

///|
#borrow(database)
extern "C" fn mutation_require_caller_transaction_ffi(
  database : LegacyDatabase,
  kind : Int32,
) -> Bool = "actql_native_sqlite_mutation_require_caller_transaction"

///|
#borrow(database, scope, key)
extern "C" fn database_lookup_claim_ordinal_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
) -> Int32 = "actql_native_sqlite_database_lookup_claim_ordinal"

///|
#borrow(database, scope, key)
extern "C" fn database_read_capacity_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
) -> Int32 = "actql_native_sqlite_database_read_capacity"

///|
#borrow(database)
extern "C" fn database_usage_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_database_usage"

///|
#borrow(database)
extern "C" fn database_result_record_count_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_result_record_count"

///|
#borrow(database)
extern "C" fn database_result_record_body_bytes_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_result_record_body_bytes"

///|
#borrow(database)
extern "C" fn database_result_reservation_count_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_result_reservation_count"

///|
#borrow(database, scope)
extern "C" fn database_capacity_usage_ffi(
  database : LegacyDatabase,
  scope : Bytes,
  scope_length : Int32,
) -> Int32 = "actql_native_sqlite_database_capacity_usage"

///|
#borrow(database)
extern "C" fn database_result_capacity_bytes_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_result_capacity_bytes"

///|
#borrow(database)
extern "C" fn database_result_capacity_objects_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_result_capacity_objects"

///|
#borrow(database)
extern "C" fn database_result_revision_ffi(database : LegacyDatabase) -> Int64 = "actql_native_sqlite_database_result_revision"

///|
#borrow(database)
extern "C" fn database_result_body_ffi(database : LegacyDatabase) -> Bytes = "actql_native_sqlite_database_result_body"

///|
#borrow(database)
extern "C" fn database_result_key_ffi(database : LegacyDatabase) -> Bytes = "actql_native_sqlite_database_result_key"

///|
#borrow(database)
extern "C" fn close_database_ffi(database : LegacyDatabase) -> Unit = "actql_native_sqlite_close_database"

///|
fn decode_message(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes)
}

///|
fn decode_diagnostic(bytes : Bytes) -> String {
  if bytes.is_empty() {
    "SQLite diagnostic detail omitted"
  } else {
    @utf8.decode_lossy(bytes)
  }
}

///|
fn valid_name(bytes : Bytes) -> Bool {
  bytes.length() > 0 && bytes.length() <= 512
}

///|
fn operation_issue(database : Database, code : Int32) -> NativeSqliteIssue {
  match code {
    1 => NotFound
    2 => Collision
    3 => Busy
    4 => BodyTooLarge
    5 => DatabaseClosed
    6 => CapacityExceeded
    _ =>
      Physical(decode_diagnostic(database_error_ffi(database.legacy_handle())))
  }
}

///|
/// Select only from trusted installer configuration bound to its source/ABI.
/// This physical diagnostic bound issues no authority or capacity reservation.
/// Omission preserves legacy behavior and does not establish a funded profile.
pub fn load_library(
  path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeSqliteIssue] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(InvalidLimit)
  }
  let encoded = @utf8.encode(path)
  let library = load_library_ffi(
    encoded,
    encoded.length(),
    diagnostic_ceiling.unwrap_or(0),
  )
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(LibraryLoad(decode_diagnostic(library_error_ffi(library))))
  }
}

///|
/// Private physical entry for the trusted installed Library caller. The caller
/// has already verified its owned component/source/recipe and nominal Host /
/// Store / epoch / current plus the original funded read-domain scope. A path,
/// heap size or successful load does not establish any of those conditions.
/// Refuse a missing selected scope before allocating the UTF-8 path copy.
pub fn load_current_component_with_custody(
  path : String,
  heap_bytes : Int64,
  diagnostic_ceiling : Int32,
  command_member~ : @filesystem.NativeObservedComponentMember? = None,
) -> Result[Library, NativeSqliteLibraryLoadError] {
  if heap_bytes < 4096L || heap_bytes > 2147483647L || diagnostic_ceiling <= 0 {
    return Err(RefusedBeforeAcquisition(InvalidLimit))
  }
  if path.is_empty() ||
    path.length() > 4096 ||
    !path.has_prefix("/") ||
    path.contains("\u{0}") {
    return Err(RefusedBeforeAcquisition(InvalidName))
  }
  if !selected_current_scope_ffi() {
    return Err(
      RefusedBeforeAcquisition(
        Physical("original SQLite read domain unavailable"),
      ),
    )
  }
  let encoded = @utf8.encode(path)
  if encoded.length() > 4096 {
    return Err(RefusedBeforeAcquisition(InvalidName))
  }
  let library = match command_member {
    Some(component) =>
      load_command_component_ffi(
        encoded,
        encoded.length(),
        diagnostic_ceiling,
        heap_bytes,
        component,
      )
    None =>
      load_current_component_ffi(
        encoded,
        encoded.length(),
        diagnostic_ceiling,
        heap_bytes,
      )
  }
  if !library_acquired_ffi(library) {
    return Err(
      RefusedBeforeAcquisition(
        Physical("original SQLite Library acquisition unavailable"),
      ),
    )
  }
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(
      CleanupRequired({
        original_issue: LibraryLoad(
          decode_diagnostic(library_error_ffi(library)),
        ),
        library: Some(library),
      }),
    )
  }
}

///|
/// Selected component only. Preserve the original current domain until this
/// Library's own cleanup ACK; this does not close managed aliases or the domain.
pub fn Library::close_checked(
  self : Library,
) -> Result[Unit, NativeSqliteIssue] {
  if library_close_checked_ffi(self) {
    Ok(())
  } else {
    Err(Physical("original SQLite Library cleanup pending"))
  }
}

///|
pub fn Library::version(self : Library) -> String {
  decode_message(library_version_ffi(self))
}

///|
/// Immutable metadata of this original physical Library, not a current,
/// reservation or read grant. None preserves legacy unbounded/unavailable
/// diagnostics; it must not be converted to a zero-byte funded bound. Closing
/// does not reissue or change the original selection.
pub fn Library::diagnostic_ceiling(self : Library) -> Int32? {
  let original = library_diagnostic_ceiling_ffi(self)
  if original > 0 {
    Some(original)
  } else {
    None
  }
}

///|
/// This Database retained its own original Library selection at creation.
/// Projection performs no SQL, reconfiguration or current check; it issues no
/// capacity. Callers still require the existing current and scoped read Owners.
pub fn Database::diagnostic_ceiling(self : Database) -> Int32? {
  let original = database_diagnostic_ceiling_ffi(self.legacy_handle())
  if original > 0 {
    Some(original)
  } else {
    None
  }
}

///|
/// Match this Database's original successful component heap selection under
/// its still-open Library and same physical process/read context. The expected
/// quantity comes from the trusted installer's original selection; do not infer
/// it from a row limit, diagnostic ceiling or current arena size. This performs
/// no SQL or managed allocation and proves neither permission, available
/// capacity, whole-Host funding nor cleanup acknowledgement. Callers still
/// validate the original Host/component/source/recipe and current authority
/// before and after use; matching a quantity is not Library identity.
pub fn Database::current_component_matches_heap(
  self : Database,
  expected_heap_bytes : Int64,
) -> Bool {
  database_current_component_matches_heap_ffi(
    self.legacy_handle(),
    expected_heap_bytes,
  )
}

///|
#borrow(database)
extern "C" fn database_retained_data_current_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_sqlite_database_retained_data_current"

///|
/// Cheap original Database/Library and idle-route lifetime only. The caller
/// retains its actual Host/capture and distinct authority checks. This does
/// not enter Read/SQL, invoke a callback, observe rows or acknowledge cleanup.
pub fn Database::retained_data_current(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.fenced else { return Err(Busy) }
    return (journal.connection.transaction_active)().bind(active => {
      if active {
        Err(Busy)
      } else {
        Ok(())
      }
    })
  }
  match database_retained_data_current_ffi(self.legacy_handle()) {
    0 => Ok(())
    1 => Err(DatabaseClosed)
    3 => Err(Busy)
    code =>
      Err(Physical("original retained DATA lifetime unavailable (\{code})"))
  }
}

///|
pub fn Library::open_database(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  if max_body_bytes < 0L {
    return Err(InvalidLimit)
  }
  let encoded = @utf8.encode(path)
  let database = Legacy(
    open_database_ffi(
      self,
      encoded,
      encoded.length(),
      max_body_bytes,
      @batch.NATIVE_BUSY_TIMEOUT_MS,
    ),
  )
  if database_ready_ffi(database.legacy_handle()) {
    Ok(database)
  } else {
    Err(
      DatabaseOpen(
        decode_diagnostic(database_error_ffi(database.legacy_handle())),
      ),
    )
  }
}

///|
fn sqlite_open_result_with_custody(
  database : Database,
) -> Result[Database, NativeSqliteOpenFailure] {
  if database_ready_ffi(database.legacy_handle()) {
    Ok(database)
  } else {
    Err({
      original_issue: DatabaseOpen(
        decode_diagnostic(database_error_ffi(database.legacy_handle())),
      ),
      database: Some(database),
    })
  }
}

///|
/// Same open/schema policy as open_database, with original failure custody for
/// callers that must retain cleanup responsibility before returning capacity.
pub fn Library::open_database_with_custody(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      open_database_ffi(
        self,
        encoded,
        encoded.length(),
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Open a retained journal without creation or schema repair. The caller must
/// first admit its original format/custody and contain the absolute path under
/// its pinned managed Root; this physical operation issues no authority.
pub fn Library::open_existing_database(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  if max_body_bytes < 0L {
    return Err(InvalidLimit)
  }
  let encoded = @utf8.encode(path)
  let database = Legacy(
    open_existing_database_ffi(
      self,
      encoded,
      encoded.length(),
      max_body_bytes,
      @batch.NATIVE_BUSY_TIMEOUT_MS,
    ),
  )
  if database_ready_ffi(database.legacy_handle()) {
    Ok(database)
  } else {
    Err(
      DatabaseOpen(
        decode_diagnostic(database_error_ffi(database.legacy_handle())),
      ),
    )
  }
}

///|
/// Never creates or repairs an original database. An unconfirmed failed-open
/// close remains in the same carrier, not a fresh-open or retry permission.
pub fn Library::open_existing_database_with_custody(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      open_existing_database_ffi(
        self,
        encoded,
        encoded.length(),
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Explicit selected Local Store facility only. The caller preserves its
/// original Root/format/flock and authority. This shares the original Library
/// and fixed heap with other live DB children; it creates no additional capacity.
pub fn Library::open_local_store_database_with_custody(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      open_local_store_database_ffi(
        self,
        encoded,
        encoded.length(),
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Restoration does not create or repair the saved Store. Both selection and
/// failed-open descriptor/DB custody remain with this same original receiver.
pub fn Library::open_existing_local_store_database_with_custody(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      open_existing_local_store_database_ffi(
        self,
        encoded,
        encoded.length(),
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Selected original adoption Journal only. Its caller retains the same
/// Session/Lock and resource supplier. This restriction supplies neither.
/// The database enters SQLite's exclusive locking mode before using WAL.
pub fn Library::open_existing_journal_database_with_custody(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      open_existing_journal_database_ffi(
        self,
        encoded,
        encoded.length(),
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Same Journal restriction for the exact exclusively created empty file.
/// Failed selection retains original open/cleanup custody without NORMAL,
/// stock-library, missing-file or schema-repair fallback.
pub fn Library::initialize_owned_journal_database_with_custody(
  self : Library,
  path : String,
  ownership : @filesystem.NativeFileOwnership,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      initialize_owned_journal_database_ffi(
        self,
        encoded,
        encoded.length(),
        ownership.device,
        ownership.inode,
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
#borrow(database, sql, expected)
extern "C" fn shared_profile_observe_ffi(
  database : LegacyDatabase,
  sql : Bytes,
  expected : Bytes,
) -> Bool = "actql_native_sqlite_shared_profile_observe"

///|
#borrow(database, sql)
extern "C" fn shared_profile_exec_ffi(
  database : LegacyDatabase,
  sql : Bytes,
) -> Bool = "actql_native_sqlite_shared_profile_exec"

///|
#borrow(database)
extern "C" fn shared_profile_finish_ffi(
  database : LegacyDatabase,
  admitted : Bool,
  fresh : Bool,
) -> Unit = "actql_native_sqlite_shared_profile_finish"

///|
/// Prepare the exact canonical Journal file and preserve the original failed
/// open custody. The caller supplies the selected file proof, original lease,
/// admitted SHM reservation, and first or retained selection.
pub fn Library::open_owned_shared_journal_with_custody(
  self : Library,
  path : String,
  ownership : @filesystem.NativeFileOwnership,
  max_body_bytes : Int64,
  shared_wal_bytes : Int64,
  existing~ : Bool,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L ||
    shared_wal_bytes <= 0L ||
    shared_wal_bytes > 2147483647L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  let database = Legacy(
    open_owned_shared_journal_ffi(
      self,
      encoded,
      encoded.length(),
      ownership.device,
      ownership.inode,
      max_body_bytes,
      shared_wal_bytes,
      if existing {
        1
      } else {
        0
      },
      @batch.NATIVE_BUSY_TIMEOUT_MS,
    ),
  )
  if database_ready_ffi(database.legacy_handle()) {
    let admitted = configure_selected_journal_profile(
      existing,
      (sql, expected) => {
        shared_profile_observe_ffi(database.legacy_handle(), sql, expected)
      },
      sql => shared_profile_exec_ffi(database.legacy_handle(), sql),
    )
    shared_profile_finish_ffi(database.legacy_handle(), admitted, !existing)
  }
  sqlite_open_result_with_custody(database)
}

///|
/// Install the generated catalog and zero ordinary usage row in the original
/// initial Write. The caller still owns installation seed rows and COMMIT.
pub fn Database::initialize_local_journal_catalog(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.catalog_initialize)()
  }
  self.with_original_store_sql(false, fn() {
    match self.run_local_catalog(0, true) {
      0 => Ok(())
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Observe the generated catalog and the actual ordinary reservation count in
/// the caller's original Read after its first SQLite data-version observation.
pub fn Database::read_local_journal_catalog(
  self : Database,
) -> Result[Int64, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.catalog_read)()
  }
  self.with_original_store_sql(true, fn() {
    match self.run_local_catalog(0, false) {
      0 => Ok(database_result_reservation_count_ffi(self.legacy_handle()))
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Install the generated Publication catalog and zero usage in the original
/// first Store Write. The owner alone decides COMMIT and handles its reply.
pub fn Database::initialize_local_publication_catalog(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.with_original_store_sql(false, fn() {
    match self.run_local_catalog(1, true) {
      0 => Ok(())
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Match the selected Publication catalog and read its own usage after the
/// first data-version observation within the original Store Read.
pub fn Database::read_local_publication_catalog(
  self : Database,
) -> Result[Int64, NativeSqliteIssue] {
  self.with_original_store_sql(false, fn() {
    match self.run_local_catalog(1, false) {
      0 => Ok(database_result_reservation_count_ffi(self.legacy_handle()))
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Check the AQLP catalog only on an original read-only private copy.
pub fn Database::inspect_local_publication_catalog(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  match self.run_local_catalog(2, false) {
    0 => Ok(())
    code => Err(operation_issue(self, code))
  }
}

///|
/// Compare the complete singleton within the canonical catalog Read. The
/// known body stays borrowed and no retained body escapes from SQLite.
pub fn Database::match_local_journal_singleton(
  self : Database,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.match_exact_rows)([
      { namespace_name, row: { key, revision, body, }, },
    ])
  }
  let namespace_name = @utf8.encode(namespace_name)
  let key = @utf8.encode(key)
  self.with_original_store_sql(true, fn() {
    match
      match_local_journal_singleton_ffi(
        self.legacy_handle(),
        namespace_name,
        namespace_name.length(),
        key,
        key.length(),
        revision,
        body,
        body.length(),
      ) {
      0 => Ok(true)
      1 => Ok(false)
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Initialize only the exact exclusively created empty file. This never opens
/// with CREATE and never repairs a previously initialized database. Ownership
/// alone is not authorization; a trusted Host must bind its original durable
/// initialization intent before calling this physical boundary.
pub fn Library::initialize_owned_database(
  self : Library,
  path : String,
  ownership : @filesystem.NativeFileOwnership,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteIssue] {
  if max_body_bytes < 0L {
    return Err(InvalidLimit)
  }
  let encoded = @utf8.encode(path)
  let database = Legacy(
    initialize_owned_database_ffi(
      self,
      encoded,
      encoded.length(),
      ownership.device,
      ownership.inode,
      max_body_bytes,
      @batch.NATIVE_BUSY_TIMEOUT_MS,
    ),
  )
  if database_ready_ffi(database.legacy_handle()) {
    Ok(database)
  } else {
    Err(
      DatabaseOpen(
        decode_diagnostic(database_error_ffi(database.legacy_handle())),
      ),
    )
  }
}

///|
/// The same exclusive-file initialization with original failed-open custody.
/// It neither creates a missing file nor repairs a retained schema. A caller
/// must keep its original durable initialization intent and file Owner.
pub fn Library::initialize_owned_database_with_custody(
  self : Library,
  path : String,
  ownership : @filesystem.NativeFileOwnership,
  max_body_bytes : Int64,
) -> Result[Database, NativeSqliteOpenFailure] {
  if max_body_bytes < 0L {
    return Err({ original_issue: InvalidLimit, database: None, })
  }
  let encoded = @utf8.encode(path)
  sqlite_open_result_with_custody(
    Legacy(
      initialize_owned_database_ffi(
        self,
        encoded,
        encoded.length(),
        ownership.device,
        ownership.inode,
        max_body_bytes,
        @batch.NATIVE_BUSY_TIMEOUT_MS,
      ),
    ),
  )
}

///|
/// Open only an isolated inspection copy. The caller always receives the
/// cleanup owner, including when SQLite open failed; inspect status before use.
pub fn Library::open_inspection_database(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Database {
  let bytes = @utf8.encode(path)
  Legacy(
    open_inspection_database_ffi(self, bytes, bytes.length(), max_body_bytes),
  )
}

///|
/// Only the original Journal inspection Owner's unique copied DB/WAL and
/// owned empty SHM. The copy remains read-only and WAL-visible; status checks
/// the matching component's actual private-index path. This supplies neither
/// copy ownership nor resources, and never changes generic inspection.
pub fn Library::open_journal_inspection_database(
  self : Library,
  path : String,
  max_body_bytes : Int64,
) -> Database {
  let bytes = @utf8.encode(path)
  Legacy(
    open_journal_inspection_database_ffi(
      self,
      bytes,
      bytes.length(),
      max_body_bytes,
    ),
  )
}

///|
pub fn Database::inspection_status(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.with_original_store_sql(true, fn() {
    if database_ready_ffi(self.legacy_handle()) &&
      inspection_schema_ffi(self.legacy_handle()) {
      Ok(())
    } else {
      Err(
        DatabaseOpen(
          decode_diagnostic(database_error_ffi(self.legacy_handle())),
        ),
      )
    }
  })
}

///|
/// Failure leaves the physical owner intact. A retry never reopens SQLite or
/// repeats inspection/initialization; success is idempotent.
pub fn Database::close_checked(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.lookup_active else { return Err(Busy) }
    (journal.connection.close)()
    journal.store_original = None
    return Ok(())
  }
  self.with_original_store_sql(true, fn() {
    if close_checked_ffi(self.legacy_handle()) {
      Ok(())
    } else {
      Err(Physical(decode_diagnostic(database_error_ffi(self.legacy_handle()))))
    }
  })
}

///|
fn Database::transaction_step_code(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> Int32 {
  match step {
    BeginDeferred => database_begin_deferred_ffi(self.legacy_handle())
    BeginImmediate => database_begin_immediate_ffi(self.legacy_handle())
    Commit => database_commit_ffi(self.legacy_handle())
    Rollback => database_rollback_ffi(self.legacy_handle())
  }
}

///|
fn Database::transaction_step_result(
  self : Database,
  code : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  match code {
    0 => Ok(())
    -2 => Err(DatabaseClosed)
    -1 => Err(Physical("SQLite transaction statement not issued"))
    _ if @batch.sqlite_contention(code) => Err(Busy)
    _ =>
      Err(Physical(decode_diagnostic(database_error_ffi(self.legacy_handle()))))
  }
}

///|
/// Execute a fixed transaction step on this same Database. Keep the original
/// SQLite result across a later routing failure without reading a mutable
/// error code after cleanup or issuing any new SQL.
pub fn Database::transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> Result[Unit, NativeSqliteTransactionFailure] {
  self.run_transaction_step(step, None)
}

///|
pub fn Database::observe_transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> NativeSqliteTransactionObservation {
  let mut state = None
  let result = self.run_transaction_step(
    step,
    Some(value => state = Some(value)),
  )
  { result, state, }
}

///|
fn Database::run_transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
  observe : ((Result[NativeSqliteTransactionState, NativeSqliteIssue]) -> Unit)?,
) -> Result[Unit, NativeSqliteTransactionFailure] {
  if self is Pinned(journal) {
    let observed = journal.transaction_step(step)
    if observe is Some(capture) && observed.state is Some(state) {
      capture(state)
    }
    return observed.result
  }
  let mut code = -1
  let result = self.with_original_store_sql(true, fn() {
    code = self.transaction_step_code(step)
    let result = self.transaction_step_result(code)
    if observe is Some(capture) {
      capture(self.read_transaction_state())
    }
    result
  })
  match result {
    Ok(_) => Ok(())
    Err(issue) => {
      let reply = match code {
        0 => SqlConfirmed
        -3 => SqlReplyLost
        value if value > 0 =>
          SqlRejected({ primary: value & 0xFF, extended: value, })
        _ => SqlNotIssued
      }
      Err({ step, reply, issue, })
    }
  }
}

///|
/// Start a deferred physical snapshot on this same connection, without a
/// write or COMMIT. The caller must explicitly stop the original transaction.
pub fn Database::begin_deferred(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(BeginDeferred).map_err(failure => failure.issue)
}

///|
/// Begin one physical SQLite transaction for an adapter operation that must
/// install several already prepared records atomically.
pub fn Database::begin_immediate(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(BeginImmediate).map_err(failure => failure.issue)
}

///|
/// Commit the current physical transaction. Application state must still be
/// committed separately by the portable owner after this succeeds.
pub fn Database::commit(self : Database) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(Commit).map_err(failure => failure.issue)
}

///|
/// Share an adapter's uncertain transaction outcome with other adapters on
/// this same physical handle. This does not classify the durable outcome or
/// authorize a replacement connection. There is no in-place fence reset.
pub fn Database::fence_transactions(self : Database) -> Unit {
  if self is Pinned(journal) {
    journal.fenced = true
    return
  }
  if !database_has_store_operation_ffi(self.legacy_handle()) {
    database_fence_transactions_ffi(self.legacy_handle())
    return
  }
  // The same physical handle stays fenced even when its routing reply fails.
  database_fence_original_store_ffi(self.legacy_handle())
}

///|
pub fn Database::transaction_fenced(self : Database) -> Bool {
  if self is Pinned(journal) {
    return journal.fenced
  }
  let before = database_enter_store_sql_ffi(self.legacy_handle(), 1)
  if before != 0 {
    return true
  }
  let fenced = database_transaction_fenced_ffi(self.legacy_handle())
  let after = database_leave_store_sql_ffi(self.legacy_handle())
  fenced || after != 0
}

///|
pub fn Database::transaction_state(
  self : Database,
) -> Result[NativeSqliteTransactionState, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => self.read_transaction_state())
}

///|
#borrow(database)
extern "C" fn database_read_data_version_ffi(
  database : LegacyDatabase,
) -> Int32 = "actql_native_sqlite_database_read_data_version"

///|
#borrow(database)
extern "C" fn database_journal_write_attempt_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_database_journal_write_attempt"

///|
/// The signed SQLite data_version and physical DML attempt observed inside the
/// same transaction. The second scalar certifies no durable outcome.
/// The caller owns the original transaction and the ordering of this access.
pub fn Database::read_data_version(
  self : Database,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.data_version)().map(version => {
      (version.to_int64(), journal.mutation_attempt)
    })
  }
  self.with_original_store_sql(true, () => {
    let code = database_read_data_version_ffi(self.legacy_handle())
    if code == 0 {
      let writes = database_journal_write_attempt_ffi(self.legacy_handle())
      if writes < 0L {
        Err(DatabaseClosed)
      } else {
        Ok((database_result_revision_ffi(self.legacy_handle()), writes))
      }
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
fn Database::read_transaction_state(
  self : Database,
) -> Result[NativeSqliteTransactionState, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.transaction_active)().map(active => {
      if active {
        ActiveSqliteTransaction
      } else {
        NoActiveSqliteTransaction
      }
    })
  }
  match database_transaction_state_ffi(self.legacy_handle()) {
    0 => Ok(NoActiveSqliteTransaction)
    1 => Ok(ActiveSqliteTransaction)
    -2 => Err(DatabaseClosed)
    _ => Err(Physical("SQLite transaction state unavailable"))
  }
}

///|
/// Roll back the current physical transaction after a failed adapter step.
pub fn Database::rollback(self : Database) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(Rollback).map_err(failure => failure.issue)
}

///|
/// Atomically installs one exact reservation when both scope limits permit it.
/// Repeating the same key and quantities is idempotent and returns false.
pub fn Database::reserve_capacity(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.reserve_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects, false,
  )
}

///|
/// Add an exact reservation to the caller's active transaction. This operation
/// never commits or rolls back; the caller must finish or retain that obligation.
/// Calling it outside a transaction is refused before any reservation is added.
pub fn Database::reserve_capacity_in_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.reserve_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects, true,
  )
}

///|
fn Database::apply_key_capacity_growth(
  self : Database,
  scope : String,
  key : String,
  previous : NativeCapacityUsage,
  next : (Int64, Int64),
  valid_limits : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard valid_limits else { return Err(InvalidLimit) }
    guard next.0 >= 0L && next.1 >= 0L else { return Err(CapacityExceeded) }
    let amount : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: next.0 - previous.reserved_bytes,
      reserved_objects: next.1 - previous.reserved_objects,
    }
    return self
      .grow_pinned_capacity(
        @host.PerKey,
        { namespace_name: scope, key, },
        {
          reserved_bytes: previous.reserved_bytes,
          reserved_objects: previous.reserved_objects,
        },
        amount,
        { reserved_bytes: next.0, reserved_objects: next.1, },
      )
      .unwrap()
  }
  self.with_original_store_sql(false, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    if !valid_limits {
      return Err(InvalidLimit)
    }
    let ready = capacity_ready_ffi(self.legacy_handle(), false)
    if ready != 0 {
      return Err(operation_issue(self, ready))
    }
    if !mutation_require_caller_transaction_ffi(self.legacy_handle(), 3) {
      return Err(operation_issue(self, -1))
    }
    if next.0 < 0L || next.1 < 0L {
      return Err(CapacityExceeded)
    }
    let store_limit = journal_reservation_limit_ffi(self.legacy_handle())
    if store_limit > 0L {
      let expected = (previous.reserved_bytes, previous.reserved_objects)
      let exact = match
        self.capacity_mutation_original(scope_bytes, key_bytes) {
        Ok(value) => value
        Err(code) => return Err(operation_issue(self, code))
      }
      if exact != Some(expected) && !(exact is None && expected == (0L, 0L)) {
        return Err(Collision)
      }
      return self
        .change_canonical_journal_reservation(
          scope_bytes,
          exact,
          Some(next),
          None,
          store_limit,
          () => {
            let code = capacity_write_key_growth_ffi(
              self.legacy_handle(),
              scope_bytes,
              scope_bytes.length(),
              key_bytes,
              key_bytes.length(),
              expected.0,
              expected.1,
              next.0,
              next.1,
              exact is None,
            )
            if code == 1 {
              2
            } else {
              code
            }
          },
        )
        .map_err(code => operation_issue(self, code))
    }
    @arithmetic.finish_journal_key_capacity_growth(
      (previous.reserved_bytes, previous.reserved_objects),
      write => {
        match
          capacity_write_key_growth_ffi(
            self.legacy_handle(),
            scope_bytes,
            scope_bytes.length(),
            key_bytes,
            key_bytes.length(),
            previous.reserved_bytes,
            previous.reserved_objects,
            next.0,
            next.1,
            write is InsertInitial,
          ) {
          0 => Ok(true)
          1 => Ok(false)
          code => Err(operation_issue(self, code))
        }
      },
      Collision,
    )
  })
}

///|
fn Database::reserve_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard reserved_bytes >= 0L &&
      reserved_objects >= 0L &&
      max_bytes >= 0L &&
      max_objects >= 0L else {
      return Err(InvalidLimit)
    }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.reserve_capacity)(
        { namespace_name: scope, key, },
        { reserved_bytes, reserved_objects, },
        { reserved_bytes: max_bytes, reserved_objects: max_objects, },
      )
    })
  }
  self.with_original_store_sql(false, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    if reserved_bytes < 0L ||
      reserved_objects < 0L ||
      max_bytes < 0L ||
      max_objects < 0L {
      return Err(InvalidLimit)
    }
    let ready = capacity_ready_ffi(self.legacy_handle(), false)
    if ready != 0 {
      return Err(operation_issue(self, ready))
    }
    let requested = (reserved_bytes, reserved_objects)
    let maximum = (max_bytes, max_objects)
    if !@arithmetic.journal_reservation_fits((0L, 0L), requested, maximum) {
      return Err(CapacityExceeded)
    }
    self.with_capacity_mutation(caller_transaction, 0, () => {
      let store_limit = journal_reservation_limit_ffi(self.legacy_handle())
      let original = self.capacity_mutation_original(scope_bytes, key_bytes)
      match original {
        Err(code) => Err(code)
        Ok(previous) =>
          match @arithmetic.journal_reservation_insert(previous, requested) {
            AlreadySatisfied if store_limit > 0L =>
              self.confirm_canonical_journal_reservation(scope_bytes, requested)
            AlreadySatisfied => Ok(false)
            DifferentOriginal => Err(2)
            Apply => {
              if store_limit > 0L {
                return self
                  .change_canonical_journal_reservation(
                    scope_bytes,
                    None,
                    Some(requested),
                    Some(maximum),
                    store_limit,
                    () => {
                      capacity_insert_ffi(
                        self.legacy_handle(),
                        scope_bytes,
                        scope_bytes.length(),
                        key_bytes,
                        key_bytes.length(),
                        reserved_bytes,
                        reserved_objects,
                      )
                    },
                  )
                  .map(_ => true)
              }
              let read = database_capacity_usage_ffi(
                self.legacy_handle(),
                scope_bytes,
                scope_bytes.length(),
              )
              if read != 0 {
                Err(read)
              } else if !@arithmetic.journal_reservation_fits(
                  self.capacity_result(),
                  requested,
                  maximum,
                ) {
                Err(6)
              } else {
                let inserted = capacity_insert_ffi(
                  self.legacy_handle(),
                  scope_bytes,
                  scope_bytes.length(),
                  key_bytes,
                  key_bytes.length(),
                  reserved_bytes,
                  reserved_objects,
                )
                if inserted == 0 {
                  Ok(true)
                } else {
                  Err(inserted)
                }
              }
            }
          }
      }
    })
  })
}

///|
/// Atomically releases only the exact reservation. A missing reservation is
/// idempotent and returns false; a mismatched reservation is a collision.
pub fn Database::release_capacity(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.release_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, false,
  )
}

///|
/// Release the exact original reservation in the caller's active transaction.
/// Never commits, rolls back or supplies a physical cleanup/admission ACK.
pub fn Database::release_capacity_in_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.release_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, true,
  )
}

///|
fn Database::release_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard reserved_bytes >= 0L && reserved_objects >= 0L else {
      return Err(InvalidLimit)
    }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.release_capacity)({ namespace_name: scope, key, }, {
        reserved_bytes,
        reserved_objects,
      })
    })
  }
  self.with_original_store_sql(true, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    if reserved_bytes < 0L || reserved_objects < 0L {
      return Err(InvalidLimit)
    }
    let ready = capacity_ready_ffi(self.legacy_handle(), false)
    if ready != 0 {
      return Err(operation_issue(self, ready))
    }
    self.with_capacity_mutation(caller_transaction, 1, () => {
      match self.capacity_mutation_original(scope_bytes, key_bytes) {
        Err(code) => Err(code)
        Ok(previous) =>
          match
            @arithmetic.journal_reservation_remove(
              previous,
              (reserved_bytes, reserved_objects),
            ) {
            AlreadySatisfied => Ok(false)
            DifferentOriginal => Err(2)
            Apply => {
              let store_limit = journal_reservation_limit_ffi(
                self.legacy_handle(),
              )
              if store_limit > 0L {
                return self
                  .change_canonical_journal_reservation(
                    scope_bytes,
                    Some((reserved_bytes, reserved_objects)),
                    None,
                    None,
                    store_limit,
                    () => {
                      capacity_delete_exact_ffi(
                        self.legacy_handle(),
                        scope_bytes,
                        scope_bytes.length(),
                        key_bytes,
                        key_bytes.length(),
                        reserved_bytes,
                        reserved_objects,
                      )
                    },
                  )
                  .map(_ => true)
              }
              let removed = capacity_delete_exact_ffi(
                self.legacy_handle(),
                scope_bytes,
                scope_bytes.length(),
                key_bytes,
                key_bytes.length(),
                reserved_bytes,
                reserved_objects,
              )
              if removed == 0 {
                Ok(true)
              } else {
                Err(removed)
              }
            }
          }
      }
    })
  })
}

///|
/// Atomically assigns a stable one-based ordinal under a bounded namespace.
/// Repeating the same key returns its original ordinal without consuming a
/// second claim.
pub fn Database::claim_ordinal(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  self
  .claim_ordinal_action(scope, key, max_claims)
  .map(action => {
    match action {
      Fresh(ordinal) | Retained(ordinal) => ordinal
    }
  })
}

///|
/// Read an already stored claim without assigning an ordinal, reserving
/// capacity or changing the caller's transaction. Absence is not evidence of
/// nonexecution or permission to claim again. The caller separately checks the
/// original grant/use binding, current authority, expiry and cleanup custody.
pub fn Database::lookup_claim_ordinal(
  self : Database,
  scope : String,
  key : String,
) -> Result[Int64?, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return (journal.connection.lookup_claim_ordinal)({
      namespace_name: scope,
      key,
    })
  }
  self.with_original_store_sql(true, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    match
      database_lookup_claim_ordinal_ffi(
        self.legacy_handle(),
        scope_bytes,
        scope_bytes.length(),
        key_bytes,
        key_bytes.length(),
      ) {
      0 => {
        let ordinal = database_result_revision_ffi(self.legacy_handle())
        if ordinal <= 0L {
          Err(Physical("invalid original claim ordinal"))
        } else {
          Ok(Some(ordinal))
        }
      }
      1 => Ok(None)
      code => Err(operation_issue(self, code))
    }
  })
}

///|
/// Preserve the existing transaction's new/original result. A retained claim
/// must not be promoted to a fresh send when its separate use record is lost.
pub fn Database::claim_ordinal_action(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  self.claim_ordinal_owned(scope, key, max_claims, false)
}

///|
/// Assign or observe the same bounded ordinal inside the caller's active TX.
/// Does not begin, commit or roll back that TX, including on refusal. The caller
/// must atomically persist its original use and retain uncertain commit custody.
/// No transaction/fenced handle refuses; this is storage, not use permission.
pub fn Database::claim_ordinal_action_in_transaction(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  self.claim_ordinal_owned(scope, key, max_claims, true)
}

///|
fn Database::claim_ordinal_owned(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
  caller_transaction : Bool,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard max_claims >= 1L else { return Err(InvalidLimit) }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.claim_ordinal)(
        { namespace_name: scope, key, },
        max_claims,
      ).map(claim => if claim.1 { Fresh(claim.0) } else { Retained(claim.0) })
    })
  }
  self.with_original_store_sql(false, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    if max_claims <= 0L {
      return Err(InvalidLimit)
    }
    let ready = capacity_ready_ffi(self.legacy_handle(), caller_transaction)
    if ready != 0 {
      return Err(operation_issue(self, ready))
    }
    self.with_capacity_mutation(caller_transaction, 2, () => {
      match
        database_lookup_claim_ordinal_ffi(
          self.legacy_handle(),
          scope_bytes,
          scope_bytes.length(),
          key_bytes,
          key_bytes.length(),
        ) {
        0 => Ok(Retained(database_result_revision_ffi(self.legacy_handle())))
        1 => {
          let code = claim_tail_ffi(
            self.legacy_handle(),
            scope_bytes,
            scope_bytes.length(),
          )
          if code != 0 {
            Err(code)
          } else {
            match
              @arithmetic.journal_next_claim_ordinal(
                database_result_revision_ffi(self.legacy_handle()),
                max_claims,
              ) {
              None => Err(6)
              Some(ordinal) => {
                let inserted = claim_insert_ffi(
                  self.legacy_handle(),
                  scope_bytes,
                  scope_bytes.length(),
                  key_bytes,
                  key_bytes.length(),
                  ordinal,
                )
                if inserted == 0 {
                  Ok(Fresh(ordinal))
                } else {
                  Err(inserted)
                }
              }
            }
          }
        }
        code => Err(code)
      }
    })
  })
}

///|
fn Database::capacity_result(self : Database) -> (Int64, Int64) {
  (
    database_result_capacity_bytes_ffi(self.legacy_handle()),
    database_result_capacity_objects_ffi(self.legacy_handle()),
  )
}

///|
fn Database::capacity_mutation_original(
  self : Database,
  scope : Bytes,
  key : Bytes,
) -> Result[(Int64, Int64)?, Int32] {
  match
    database_read_capacity_ffi(
      self.legacy_handle(),
      scope,
      scope.length(),
      key,
      key.length(),
    ) {
    0 => Ok(Some(self.capacity_result()))
    1 => Ok(None)
    code => Err(code)
  }
}

///|
fn sqlite_capacity_reply_code(code : Int32) -> Int32 {
  if @batch.sqlite_contention(code) {
    3
  } else {
    -1
  }
}

///|
fn[T] Database::with_capacity_mutation(
  self : Database,
  caller_transaction : Bool,
  kind : Int32,
  body : () -> Result[T, Int32],
) -> Result[T, NativeSqliteIssue] {
  if caller_transaction {
    if !mutation_require_caller_transaction_ffi(self.legacy_handle(), kind) {
      return Err(operation_issue(self, -1))
    }
    return body().map_err(code => operation_issue(self, code))
  }
  let started = database_begin_immediate_ffi(self.legacy_handle())
  if started != 0 {
    return Err(operation_issue(self, sqlite_capacity_reply_code(started)))
  }
  let value = match body() {
    Ok(value) => value
    Err(code) => return Err(self.finish_capacity_failure(false, code, code))
  }
  let prepared = capacity_prepare_commit_ffi(self.legacy_handle())
  if prepared != 0 {
    return Err(
      self.finish_capacity_failure(
        false,
        sqlite_capacity_reply_code(prepared),
        prepared,
      ),
    )
  }
  let committed = capacity_commit_ffi(self.legacy_handle())
  if committed == 0 {
    Ok(value)
  } else {
    Err(
      self.finish_capacity_failure(
        true,
        sqlite_capacity_reply_code(committed),
        committed,
      ),
    )
  }
}

///|
fn Database::finish_capacity_failure(
  self : Database,
  committing : Bool,
  operation : Int32,
  primary : Int32,
) -> NativeSqliteIssue {
  let initial = database_transaction_state_ffi(self.legacy_handle())
  let (rollback, state) = if initial == 1 {
    let reply = capacity_rollback_ffi(self.legacy_handle())
    (reply, database_transaction_state_ffi(self.legacy_handle()))
  } else {
    (-1, initial)
  }
  let failure = if !committing {
    @arithmetic.BodyRefused
  } else if operation == 3 {
    @arithmetic.CommitBusy
  } else {
    @arithmetic.CommitUncertain
  }
  if @arithmetic.journal_mutation_failure_confirmed(
      failure,
      state == 0,
      rollback == 0 || rollback == -1,
    ) {
    operation_issue(self, operation)
  } else {
    capacity_fence_ffi(
      self.legacy_handle(),
      committing,
      primary,
      rollback,
      state,
    )
    operation_issue(self, -1)
  }
}

///|
/// Lookup only: neither a missing reservation nor its retained amounts permit
/// another reserve, physical launch, release or mutation.
pub fn Database::read_capacity(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return (journal.connection.read_capacity)({ namespace_name: scope, key, }).bind(amount => {
        match amount {
          Some(value) =>
            Ok({
              reserved_bytes: value.reserved_bytes,
              reserved_objects: value.reserved_objects,
            })
          None => Err(NotFound)
        }
      },
    )
  }
  self.with_original_store_sql(true, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    let code = database_read_capacity_ffi(
      self.legacy_handle(),
      scope_bytes,
      scope_bytes.length(),
      key_bytes,
      key_bytes.length(),
    )
    if code == 0 {
      Ok({
        reserved_bytes: database_result_capacity_bytes_ffi(self.legacy_handle()),
        reserved_objects: database_result_capacity_objects_ffi(
          self.legacy_handle(),
        ),
      })
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
/// Physical totals only, in the same connection's current SQLite view. A
/// caller-owned transaction may include uncommitted rows; this is no durable
/// publication fact and never completes the caller's transaction.
pub fn Database::database_usage(
  self : Database,
) -> Result[NativeDatabaseUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.database_usage)()
  }
  self.with_original_store_sql(true, fn() {
    let code = database_usage_ffi(self.legacy_handle())
    if code == 0 {
      Ok({
        record_count: database_result_record_count_ffi(self.legacy_handle()),
        body_bytes: database_result_record_body_bytes_ffi(self.legacy_handle()),
        reservation_count: database_result_reservation_count_ffi(
          self.legacy_handle(),
        ),
      })
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
pub fn Database::capacity_usage(
  self : Database,
  scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) else { return Err(InvalidName) }
    return (journal.connection.capacity_usage)(scope).map(value => {
      reserved_bytes: value.reserved_bytes,
      reserved_objects: value.reserved_objects,
    })
  }
  self.with_original_store_sql(true, fn() {
    let scope_bytes = @utf8.encode(scope)
    if !valid_name(scope_bytes) {
      return Err(InvalidName)
    }
    let code = if journal_reservation_limit_ffi(self.legacy_handle()) > 0L {
      read_journal_namespace_usage_ffi(
        self.legacy_handle(),
        scope_bytes,
        scope_bytes.length(),
      )
    } else {
      database_capacity_usage_ffi(
        self.legacy_handle(),
        scope_bytes,
        scope_bytes.length(),
      )
    }
    if code == 0 {
      Ok({
        reserved_bytes: database_result_capacity_bytes_ffi(self.legacy_handle()),
        reserved_objects: database_result_capacity_objects_ffi(
          self.legacy_handle(),
        ),
      })
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
pub fn Database::close(self : Database) -> Unit {
  if self is Pinned(_) {
    ignore(self.close_checked())
    return
  }
  if database_has_store_operation_ffi(self.legacy_handle()) {
    ignore(self.close_checked())
  } else {
    close_database_ffi(self.legacy_handle())
  }
}
