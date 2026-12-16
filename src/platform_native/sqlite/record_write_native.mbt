///|
#borrow(database, sql, scope, key, body, reply)
extern "C" fn record_write_ffi(
  database : LegacyDatabase,
  sql : Bytes,
  sql_length : Int32,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  body : Bytes,
  body_length : Int32,
  body_slot : Int32,
  revision : Int64,
  revision_slot : Int32,
  observe_insert_fault : Bool,
  reply : FixedArray[Int64],
) -> Unit = "actql_native_sqlite_record_write"

///|
#borrow(database)
extern "C" fn record_write_clear_result_ffi(database : LegacyDatabase) -> Unit = "actql_native_sqlite_record_write_clear_result"

///|
#borrow(database)
extern "C" fn record_write_lookup_generation_ffi(
  database : LegacyDatabase,
) -> Int64 = "actql_native_sqlite_record_write_lookup_generation"

///|
#borrow(database)
extern "C" fn record_write_autocommit_ffi(database : LegacyDatabase) -> Bool = "actql_native_sqlite_record_write_autocommit"

///|
fn Database::write_record(
  self : Database,
  namespace_name : String,
  key : String,
  body : Bytes,
  mutation : @batch.RecordMutation,
  extent : Int64?,
) -> Result[Int64, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(namespace_name)) &&
      valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    if journal.fenced {
      return Err(Physical("Local Journal transaction is fenced"))
    }
    journal.note_mutation_attempt()
    return (journal.connection.mutate_record)(
      mutation,
      { namespace_name, key, },
      body,
      extent.unwrap_or(journal.max_body_bytes),
    )
  }
  let scope = @utf8.encode(namespace_name)
  let key = @utf8.encode(key)
  guard valid_name(scope) && valid_name(key) else { return Err(InvalidName) }
  guard database_ready_ffi(self.legacy_handle()) else {
    return Err(DatabaseClosed)
  }
  guard record_write_lookup_generation_ffi(self.legacy_handle()) == 0L else {
    return Err(operation_issue(self, -1))
  }
  record_write_clear_result_ffi(self.legacy_handle())
  if mutation is @batch.RemoveRecord(_) &&
    (
      database_transaction_fenced_ffi(self.legacy_handle()) ||
      record_write_autocommit_ffi(self.legacy_handle())
    ) {
    return Err(BodyTooLarge)
  }
  let maximum = match extent {
    Some(bytes) => bytes
    None => cursor_body_limit_ffi(self.legacy_handle())
  }
  match mutation.admit(maximum, body.length().to_int64()) {
    Ok(_) => ()
    Err(@batch.MutationBodyTooLarge) => return Err(BodyTooLarge)
    Err(@batch.MutationCollision) => return Err(Collision)
    Err(_) => return Err(operation_issue(self, -1))
  }
  let selected = mutation.select()
  let reply = FixedArray::make(5, 0L)
  record_write_ffi(
    self.legacy_handle(),
    selected.sql,
    selected.sql.length(),
    scope,
    scope.length(),
    key,
    key.length(),
    body,
    body.length(),
    selected.body_slot,
    selected.revision,
    selected.revision_slot,
    mutation is @batch.InsertRecord &&
    namespace_name == @batch.PUBLICATION_INDEX_NAMESPACE,
    reply,
  )
  mutation
  .outcome(
    reply[0].to_int(),
    reply[1].to_int(),
    reply[2],
    reply[3] != 0L,
    reply[4] != 0L,
  )
  .map_err(issue => {
    match issue {
      @batch.MutationBodyTooLarge => BodyTooLarge
      @batch.MutationCollision => Collision
      @batch.MutationBusy => Busy
      @batch.MutationSqlFailure => operation_issue(self, -1)
      @batch.MutationUnexpectedCount =>
        self.write_diagnostic("journal insert did not affect exactly one row")
      @batch.MutationReplyLost =>
        self.write_diagnostic("injected lost journal insert reply")
    }
  })
}

///|
fn Database::write_diagnostic(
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

///|
pub fn Database::insert(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.with_original_store_sql(false, () => {
    self.insert_in_scope(scope, key, body)
  })
}

///|
fn Database::insert_in_scope(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.write_record(scope, key, body, @batch.InsertRecord, None)
}

///|
pub fn Database::compare_exchange(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    if expected_revision < 0L {
      guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
        return Err(InvalidName)
      }
      return Err(Collision)
    }
    self.write_record(
      scope,
      key,
      body,
      @batch.ReplaceRecord(expected_revision),
      None,
    )
  })
}

///|
/// Remove the exact original row in the caller's own active Write, without
/// acknowledging its COMMIT or changing its reservation.
pub fn Database::remove_exact(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  expected_body : Bytes,
) -> Result[Unit, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    if expected_revision < 0L {
      guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
        return Err(InvalidName)
      }
      return Err(Collision)
    }
    self
    .write_record(
      scope,
      key,
      expected_body,
      @batch.RemoveRecord(expected_revision),
      None,
    )
    .map(_ => ())
  })
}
