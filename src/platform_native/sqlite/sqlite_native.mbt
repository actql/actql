///|
type Library

///|
type LegacyDatabase = @legacy_handle.LegacyDatabase

///|
fn Database::legacy_handle(self : Database) -> LegacyDatabase {
  match self {
    Legacy(handle) => handle
    Pinned(_) =>
      abort("the fixed Journal cannot use the legacy SQLite provider")
  }
}

///|
fn legacy_sqlite_original(
  legacy : LegacyDatabase,
) -> @legacy_handle.LegacyDatabase? {
  Some(legacy)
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
fn Database::legacy_client_read_evidence_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  self.with_original_store_sql(false, fn() {
    match client_read_evidence_schema_ffi(self.legacy_handle()) {
      0 => Ok(0)
      1 => Ok(1)
      code => Err(operation_issue(self, code))
    }
  })
}

///|
fn Database::legacy_install_client_read_evidence_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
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
fn Database::legacy_client_read_evidence_usage(
  self : Database,
  request_wire : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  let request = @utf8.encode(request_wire)
  if request.length() < 1 ||
    request.length() > 4096 ||
    max_entries < 0L ||
    max_body_bytes < 0L {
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
fn Database::legacy_publication_read_evidence_scope_usage(
  self : Database,
  scope_cid : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  let scope = @utf8.encode(scope_cid)
  if scope.length() != 71 || max_entries < 0L || max_body_bytes < 0L {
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
fn Database::legacy_client_run_definition_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue] {
  self.with_original_store_sql(false, fn() {
    match client_run_definition_schema_ffi(self.legacy_handle()) {
      0 => Ok(0)
      1 => Ok(1)
      _ => Err(Physical("Run definition index unavailable or unsupported"))
    }
  })
}

///|
fn Database::legacy_install_client_run_definition_schema(
  self : Database,
  max_inspect_rows : Int64,
) -> Result[Unit, NativeSqliteIssue] {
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
fn Database::legacy_client_run_definition_key(
  self : Database,
  definition_cid : String,
) -> Result[String?, NativeSqliteIssue] {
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
fn Database::legacy_retained_data_current(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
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
fn Database::legacy_initialize_local_journal_catalog(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.with_original_store_sql(false, fn() {
    match self.run_local_catalog(0, true) {
      0 => Ok(())
      code => Err(operation_issue(self, code))
    }
  })
}

///|
fn Database::legacy_read_local_journal_catalog(
  self : Database,
) -> Result[Int64, NativeSqliteIssue] {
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
fn Database::legacy_match_local_journal_singleton(
  self : Database,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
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
fn Database::legacy_close_checked(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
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
fn Database::legacy_transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> Result[Unit, NativeSqliteTransactionFailure] {
  self.run_transaction_step(step, None)
}

///|
fn Database::legacy_observe_transaction_step(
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
fn Database::legacy_fence_transactions(self : Database) -> Unit {
  if !database_has_store_operation_ffi(self.legacy_handle()) {
    database_fence_transactions_ffi(self.legacy_handle())
    return
  }
  // The same physical handle stays fenced even when its routing reply fails.
  database_fence_original_store_ffi(self.legacy_handle())
}

///|
fn Database::legacy_transaction_fenced(self : Database) -> Bool {
  let before = database_enter_store_sql_ffi(self.legacy_handle(), 1)
  if before != 0 {
    return true
  }
  let fenced = database_transaction_fenced_ffi(self.legacy_handle())
  let after = database_leave_store_sql_ffi(self.legacy_handle())
  fenced || after != 0
}

///|
fn Database::legacy_transaction_state(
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
fn Database::legacy_read_data_version(
  self : Database,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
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
  match database_transaction_state_ffi(self.legacy_handle()) {
    0 => Ok(NoActiveSqliteTransaction)
    1 => Ok(ActiveSqliteTransaction)
    -2 => Err(DatabaseClosed)
    _ => Err(Physical("SQLite transaction state unavailable"))
  }
}

///|
fn Database::legacy_apply_key_capacity_growth(
  self : Database,
  scope : String,
  key : String,
  previous : NativeCapacityUsage,
  next : (Int64, Int64),
  valid_limits : Bool,
) -> Result[Unit, NativeSqliteIssue] {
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
fn Database::legacy_reserve_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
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
              let mut maximum = maximum
              if store_limit > 0L {
                for peer in @host.client_store_capacity_peers(scope) {
                  let (_, bytes, objects) = match
                    self.canonical_namespace_totals(@utf8.encode(peer)) {
                    Ok(value) => value
                    Err(code) => return Err(code)
                  }
                  if bytes > maximum.0 || objects > maximum.1 {
                    return Err(6)
                  }
                  maximum = (maximum.0 - bytes, maximum.1 - objects)
                }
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
fn Database::legacy_release_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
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
fn Database::legacy_lookup_claim_ordinal(
  self : Database,
  scope : String,
  key : String,
) -> Result[Int64?, NativeSqliteIssue] {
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
fn Database::legacy_claim_ordinal_owned(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
  caller_transaction : Bool,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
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
fn Database::legacy_read_capacity(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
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
fn Database::legacy_database_usage(
  self : Database,
) -> Result[NativeDatabaseUsage, NativeSqliteIssue] {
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
fn Database::legacy_capacity_usage(
  self : Database,
  scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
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
fn Database::legacy_close(self : Database) -> Unit {
  if database_has_store_operation_ffi(self.legacy_handle()) {
    ignore(self.close_checked())
  } else {
    close_database_ffi(self.legacy_handle())
  }
}

///|
fn legacy_original_transaction_fenced(legacy : LegacyDatabase) -> Bool {
  database_transaction_fenced_ffi(legacy)
}
