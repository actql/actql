///|
#borrow(database, sql)
extern "C" fn cursor_open_ffi(
  database : LegacyDatabase,
  sql : Bytes,
  length : Int32,
  cache_slot : Int32,
) -> Int32 = "actql_native_sqlite_record_cursor_open"

///|
#borrow(database, bytes)
extern "C" fn cursor_bind_text_ffi(
  database : LegacyDatabase,
  slot : Int32,
  bytes : Bytes,
  length : Int32,
) -> Int32 = "actql_native_sqlite_record_cursor_bind_text"

///|
#borrow(database)
extern "C" fn cursor_step_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_record_cursor_step"

///|
#borrow(database)
extern "C" fn cursor_integer_ffi(
  database : LegacyDatabase,
  column : Int32,
) -> Int64 = "actql_native_sqlite_record_cursor_integer"

///|
#borrow(database)
extern "C" fn cursor_extent_ffi(
  database : LegacyDatabase,
  column : Int32,
) -> Int32 = "actql_native_sqlite_record_cursor_extent"

///|
#borrow(database)
extern "C" fn cursor_body_limit_ffi(database : LegacyDatabase) -> Int64 = "actql_native_sqlite_record_cursor_body_limit"

///|
#borrow(database)
extern "C" fn cursor_copy_ffi(
  database : LegacyDatabase,
  key_length : Int32,
  body_column : Int32,
  body_length : Int32,
) -> Int32 = "actql_native_sqlite_record_cursor_copy"

///|
#borrow(database)
extern "C" fn cursor_cached_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_record_cursor_cached"

///|
#borrow(database)
extern "C" fn cursor_finish_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_record_cursor_finish"

///|
priv enum RecordCursorCache {
  PointCursor
  ScanCursor
}

///|
fn[T] Database::with_record_cursor(
  self : Database,
  selection : @batch.Selection,
  cache : RecordCursorCache,
  finish_required : Bool,
  read : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  let sql = @utf8.encode(selection.sql)
  let cache_slot = if selection.reuse {
    match cache {
      PointCursor => 1
      ScanCursor => 2
    }
  } else {
    0
  }
  let setup = cursor_open_ffi(
    self.legacy_handle(),
    sql,
    sql.length(),
    cache_slot,
  )
  if setup != 0 {
    return Err(operation_issue(self, setup))
  }
  let original = read()
  let cached = cursor_cached_ffi(self.legacy_handle())
  let finished = cursor_finish_ffi(self.legacy_handle())
  if finished != 0 &&
    record_cursor_requires_finish(original, cached, finish_required) {
    Err(operation_issue(self, finished))
  } else {
    original
  }
}

///|
fn[T] record_cursor_requires_finish(
  original : Result[T, NativeSqliteIssue],
  cached : Bool,
  finish_required : Bool,
) -> Bool {
  finish_required || original is Ok(_) || (cached && original is Err(NotFound))
}

///|
fn Database::read_cursor_row(
  self : Database,
  binds : Array[Bytes],
) -> Result[Unit, NativeSqliteIssue] {
  for slot, bytes in binds {
    let code = cursor_bind_text_ffi(
      self.legacy_handle(),
      slot + 1,
      bytes,
      bytes.length(),
    )
    if code != 0 {
      return Err(operation_issue(self, code))
    }
  }
  let step = cursor_step_ffi(self.legacy_handle())
  if step == 0 {
    Ok(())
  } else {
    Err(operation_issue(self, step))
  }
}

///|
fn Database::cursor_header(
  self : Database,
  revision_column : Int32,
  metadata_only : Bool,
) -> NativeJournalHeader {
  {
    revision: cursor_integer_ffi(self.legacy_handle(), revision_column),
    body_bytes: if metadata_only {
      cursor_integer_ffi(self.legacy_handle(), revision_column + 1)
    } else {
      cursor_extent_ffi(self.legacy_handle(), revision_column + 1).to_int64()
    },
  }
}

///|
fn Database::invalid_cursor_record(
  self : Database,
  message : String,
) -> NativeSqliteIssue {
  Physical(
    match self.diagnostic_ceiling() {
      Some(limit) if message.length() > limit => decode_diagnostic(b"")
      _ => message
    },
  )
}
