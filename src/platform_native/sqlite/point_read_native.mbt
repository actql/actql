///|
fn Database::read_point(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return journal
      .observe_header(@host.ReadKey({ namespace_name: scope, key, }))
      .map(header => {
        revision: header.revision,
        body_bytes: header.body_bytes,
      })
  }
  let scope_bytes = @utf8.encode(scope)
  let key_bytes = @utf8.encode(key)
  guard valid_name(scope_bytes) && valid_name(key_bytes) else {
    return Err(InvalidName)
  }
  let metadata_only = read.metadata_only()
  self.with_record_cursor(read.select(), PointCursor, metadata_only, () => {
    match self.read_cursor_row([scope_bytes, key_bytes]) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let header = self.cursor_header(0, metadata_only)
    let storage_is_blob = read is @batch.PointBody(_) ||
      cursor_integer_ffi(self.legacy_handle(), 2) == 1L
    match
      read.validate_row(
        cursor_body_limit_ffi(self.legacy_handle()),
        header.revision,
        header.body_bytes,
        storage_is_blob,
      ) {
      Ok(_) => ()
      Err(@batch.InvalidPointRecord) =>
        return Err(self.invalid_cursor_record("invalid stored journal record"))
      Err(@batch.InvalidPointHeader) =>
        return Err(self.invalid_cursor_record("invalid stored journal header"))
      Err(@batch.PointOriginalChanged) => return Err(Collision)
      Err(@batch.PointBodyTooLarge) => return Err(BodyTooLarge)
    }
    if !metadata_only {
      let code = cursor_copy_ffi(
        self.legacy_handle(),
        -1,
        1,
        header.body_bytes.to_int(),
      )
      if code != 0 {
        return Err(operation_issue(self, code))
      }
    }
    Ok(header)
  })
}

///|
fn Database::read_point_value(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    let target = @host.ReadKey({ namespace_name: scope, key, })
    let observed = match read {
      @batch.PointBody(limit) => journal.read_body(target, limit)
      @batch.PointOriginal(revision, body_bytes) =>
        journal.read_original(target, { key, revision, body_bytes, })
      _ => Err(Physical("journal copy requires a body selection"))
    }
    return observed.map(row => { revision: row.revision, body: row.body, })
  }
  self
  .read_point(scope, key, read)
  .map(header => {
    revision: header.revision,
    body: database_result_body_ffi(self.legacy_handle()),
  })
}

///|
pub fn Database::read(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point_value(scope, key, @batch.PointBody(None))
  })
}

///|
/// Observe a row's revision and length within the original database ceiling.
pub fn Database::read_header(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point(scope, key, @batch.PointHeader)
  })
}

///|
/// Apply the caller's ceiling before the copies. The database's own ceiling
/// still applies, and the caller remains responsible for SQLite's backing.
pub fn Database::read_with_body_limit(
  self : Database,
  scope : String,
  key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    guard max_body_bytes >= 0L else { return Err(InvalidLimit) }
    self.read_point_value(scope, key, @batch.PointBody(Some(max_body_bytes)))
  })
}

///|
/// Observe the next copy's required extent without copying its body. The
/// observation supplies neither backing nor authority.
pub fn Database::observe_body_extent(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    self.read_point(scope, key, @batch.PointExtent)
  })
}

///|
/// The copied row must still match the observed revision, storage type and
/// extent. Its caller owns both copies and the original SQLite backing.
pub fn Database::read_exact_body_extent(
  self : Database,
  scope : String,
  key : String,
  original : NativeJournalHeader,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  guard original.revision >= 0L &&
    original.body_bytes >= 0L &&
    original.body_bytes <= 2147483647L else {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, () => {
    self.read_point_value(
      scope,
      key,
      @batch.PointOriginal(original.revision, original.body_bytes),
    )
  })
}
