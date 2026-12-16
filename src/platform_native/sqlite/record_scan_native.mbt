///|
#borrow(database)
extern "C" fn scan_test_refusal_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_record_cursor_test_refusal"

///|
fn Database::scan_row(
  self : Database,
  scope : Bytes,
  after_key : Bytes,
  expected_key : Bytes?,
  selection : @batch.Scan,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  let binds = match expected_key {
    Some(key) => [scope, after_key, key]
    None => [scope, after_key]
  }
  match self.read_cursor_row(binds) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let observe = selection.observes_only()
  let key_bytes = cursor_extent_ffi(self.legacy_handle(), 0)
  let header = self.cursor_header(1, observe)
  match
    selection.validate_row(
      cursor_body_limit_ffi(self.legacy_handle()),
      key_bytes,
      header.revision,
      header.body_bytes,
      cursor_integer_ffi(self.legacy_handle(), 3) == 1L,
      expected_key is None || cursor_integer_ffi(self.legacy_handle(), 4) == 1L,
    ) {
    Ok(_) => ()
    Err(@batch.InvalidScanRecord) =>
      return Err(self.invalid_cursor_record("invalid stored journal record"))
    Err(@batch.ScanOriginalChanged) => return Err(Collision)
    Err(@batch.ScanBodyTooLarge) => return Err(BodyTooLarge)
  }
  let code = cursor_copy_ffi(
    self.legacy_handle(),
    key_bytes,
    2,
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
  if self is Pinned(journal) {
    let original = journal.observe_scan_header(scope, after_key)
    return original.map(header => {
      (
        header.key,
        { revision: header.revision, body_bytes: header.body_bytes, },
      )
    })
  }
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
    database_ready_ffi(self.legacy_handle()) &&
    scan_test_refusal_ffi(self.legacy_handle()) {
    return Err(operation_issue(self, -1))
  }
  let header = match
    self.with_record_cursor(scan.select(scope), ScanCursor, false, () => {
      self.scan_row(namespace_name, after, expected_key, scan)
    }) {
    Ok(header) => header
    Err(issue) => return Err(issue)
  }
  let key = @utf8.decode(database_result_key_ffi(self.legacy_handle())) catch {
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
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) &&
      @utf8.encode(after_key).length() <= 512 else {
      return Err(InvalidName)
    }
    let target = @host.ReadAfter({ namespace_name: scope, key: after_key, })
    let observed = match scan {
      @batch.Read(limit) => journal.read_body(target, limit)
      @batch.CopyOriginal(revision, body_bytes) =>
        match expected_key {
          Some(key) if valid_name(@utf8.encode(key)) =>
            journal.read_original(target, { key, revision, body_bytes, })
          _ => Err(InvalidName)
        }
      @batch.Observe => Err(Physical("scanned copy requires a body selection"))
    }
    return observed.map(row => {
      key: row.key,
      revision: row.revision,
      body: row.body,
    })
  }
  self
  .scan_record(scope, after_key, expected_key, scan)
  .map(selected => {
    let (key, header) = selected
    {
      key,
      revision: header.revision,
      body: database_result_body_ffi(self.legacy_handle()),
    }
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
