///|
#borrow(database, sql)
extern "C" fn scan_open_ffi(
  database : Database,
  sql : Bytes,
  length : Int32,
  reuse : Bool,
) -> Int32 = "actql_native_sqlite_record_scan_open"

///|
#borrow(database, bytes)
extern "C" fn scan_bind_text_ffi(
  database : Database,
  slot : Int32,
  bytes : Bytes,
  length : Int32,
) -> Int32 = "actql_native_sqlite_record_scan_bind_text"

///|
#borrow(database)
extern "C" fn scan_step_ffi(database : Database) -> Int32 = "actql_native_sqlite_record_scan_step"

///|
#borrow(database)
extern "C" fn scan_integer_ffi(database : Database, column : Int32) -> Int64 = "actql_native_sqlite_record_scan_integer"

///|
#borrow(database)
extern "C" fn scan_extent_ffi(database : Database, column : Int32) -> Int32 = "actql_native_sqlite_record_scan_extent"

///|
#borrow(database)
extern "C" fn scan_body_limit_ffi(database : Database) -> Int64 = "actql_native_sqlite_record_scan_body_limit"

///|
#borrow(database)
extern "C" fn scan_test_refusal_ffi(database : Database) -> Bool = "actql_native_sqlite_record_scan_test_refusal"

///|
#borrow(database)
extern "C" fn scan_copy_ffi(
  database : Database,
  key_length : Int32,
  body_length : Int32,
) -> Int32 = "actql_native_sqlite_record_scan_copy"

///|
#borrow(database)
extern "C" fn scan_cached_ffi(database : Database) -> Bool = "actql_native_sqlite_record_scan_cached"

///|
#borrow(database)
extern "C" fn scan_finish_ffi(database : Database) -> Int32 = "actql_native_sqlite_record_scan_finish"

///|
fn Database::scan_row(
  self : Database,
  scope : Bytes,
  after_key : Bytes,
  expected_key : Bytes?,
  selection : @batch.Scan,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  for slot, bytes in [scope, after_key] {
    let code = scan_bind_text_ffi(self, slot + 1, bytes, bytes.length())
    if code != 0 {
      return Err(operation_issue(self, code))
    }
  }
  if expected_key is Some(key) {
    let code = scan_bind_text_ffi(self, 3, key, key.length())
    if code != 0 {
      return Err(operation_issue(self, code))
    }
  }
  let step = scan_step_ffi(self)
  if step != 0 {
    return Err(operation_issue(self, step))
  }
  let observe = selection.observes_only()
  let key_bytes = scan_extent_ffi(self, 0)
  let header : NativeJournalHeader = {
    revision: scan_integer_ffi(self, 1),
    body_bytes: if observe {
      scan_integer_ffi(self, 2)
    } else {
      scan_extent_ffi(self, 2).to_int64()
    },
  }
  match
    selection.validate_row(
      scan_body_limit_ffi(self),
      key_bytes,
      header.revision,
      header.body_bytes,
      scan_integer_ffi(self, 3) == 1L,
      expected_key is None || scan_integer_ffi(self, 4) == 1L,
    ) {
    Ok(_) => ()
    Err(@batch.InvalidScanRecord) => {
      let message = "invalid stored journal record"
      return Err(
        Physical(
          match self.diagnostic_ceiling() {
            Some(limit) if message.length() > limit => decode_diagnostic(b"")
            _ => message
          },
        ),
      )
    }
    Err(@batch.ScanOriginalChanged) => return Err(Collision)
    Err(@batch.ScanBodyTooLarge) => return Err(BodyTooLarge)
  }
  let code = scan_copy_ffi(
    self,
    key_bytes,
    if observe {
      -1
    } else {
      header.body_bytes.to_int()
    },
  )
  if code != 0 {
    Err(operation_issue(self, code))
  } else {
    Ok(header)
  }
}

///|
fn Database::scan_record(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String?,
  scan : @batch.Scan,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  let namespace_name = @utf8.encode(scope)
  let after = @utf8.encode(after_key)
  let expected_key = expected_key.map(key => @utf8.encode(key))
  guard valid_name(namespace_name) && after.length() <= 512 else {
    return Err(InvalidName)
  }
  if expected_key is Some(key) && !valid_name(key) {
    return Err(InvalidName)
  }
  if scope == @batch.SUBMISSION_NAMES_NAMESPACE &&
    database_ready_ffi(self) &&
    scan_test_refusal_ffi(self) {
    return Err(operation_issue(self, -1))
  }
  let selection = scan.select(scope)
  let sql = @utf8.encode(selection.sql)
  let setup = scan_open_ffi(self, sql, sql.length(), selection.reuse)
  if setup != 0 {
    return Err(operation_issue(self, setup))
  }
  let observed = self.scan_row(namespace_name, after, expected_key, scan)
  let cached = scan_cached_ffi(self)
  let finished = scan_finish_ffi(self)
  if finished != 0 &&
    (observed is Ok(_) || (cached && observed is Err(NotFound))) {
    return Err(operation_issue(self, finished))
  }
  let header = match observed {
    Ok(header) => header
    Err(issue) => return Err(issue)
  }
  let key = @utf8.decode(database_result_key_ffi(self)) catch {
    _ => return Err(Physical("invalid stored journal key"))
  }
  Ok((key, header))
}

///|
fn Database::scan_entry(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String?,
  scan : @batch.Scan,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self
  .scan_record(scope, after_key, expected_key, scan)
  .map(selected => {
    let (key, header) = selected
    { key, revision: header.revision, body: database_result_body_ffi(self), }
  })
}

///|
/// Returns the next record in binary key order. An empty cursor starts at
/// the first record and a refused row never advances the cursor.
pub fn Database::scan_after(
  self : Database,
  scope : String,
  after_key : String,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.scan_entry(scope, after_key, None, @batch.Read(None))
  })
}

///|
/// Apply an additional ceiling before either readback copy. This neither
/// reserves backing nor authorizes access to the original.
pub fn Database::scan_after_with_body_limit(
  self : Database,
  scope : String,
  after_key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    guard max_body_bytes >= 0L else { return Err(InvalidLimit) }
    self.scan_entry(scope, after_key, None, @batch.Read(Some(max_body_bytes)))
  })
}

///|
/// Observe only the next key and row extent, without copying its body.
pub fn Database::observe_scan_body_extent(
  self : Database,
  scope : String,
  after_key : String,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.scan_record(scope, after_key, None, @batch.Observe)
  })
}

///|
/// The original Read must fund both body copies before use. Revalidate the
/// ordered first row rather than reading the previously observed key directly.
pub fn Database::scan_exact_body_extent(
  self : Database,
  scope : String,
  after_key : String,
  expected_key : String,
  original : NativeJournalHeader,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  guard original.revision >= 0L &&
    original.body_bytes >= 0L &&
    original.body_bytes <= 2147483647L else {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, () => {
    self.scan_entry(
      scope,
      after_key,
      Some(expected_key),
      @batch.CopyOriginal(original.revision, original.body_bytes),
    )
  })
}
