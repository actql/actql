///|
fn Database::legacy_read_point(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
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
fn Database::legacy_read_point_value(
  self : Database,
  scope : String,
  key : String,
  read : @batch.PointRead,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self
  .read_point(scope, key, read)
  .map(header => {
    revision: header.revision,
    body: database_result_body_ffi(self.legacy_handle()),
  })
}
