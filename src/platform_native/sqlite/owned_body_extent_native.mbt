///|
#borrow(database, scope, key, body)
extern "C" fn insert_body_extent_ffi(
  database : Database,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  body : Bytes,
  body_length : Int32,
  body_extent : Int64,
) -> Int32 = "actql_native_sqlite_database_insert_with_body_extent"

///|
#borrow(database, scope, key, body)
extern "C" fn compare_exchange_body_extent_ffi(
  database : Database,
  scope : Bytes,
  scope_length : Int32,
  key : Bytes,
  key_length : Int32,
  revision : Int64,
  body : Bytes,
  body_length : Int32,
  body_extent : Int64,
) -> Int32 = "actql_native_sqlite_database_compare_exchange_with_body_extent"

///|
/// The enclosing original Owner has already backed these exact Bytes and
/// SQLite's transient binding. The extent is checked against the actual input;
/// it grants no capacity, changes no default ceiling and acknowledges no COMMIT.
pub fn Database::insert_with_body_extent(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
  body_extent : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  if body_extent < 0L || body_extent != body.length().to_int64() {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(false, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    let code = insert_body_extent_ffi(
      self,
      scope_bytes,
      scope_bytes.length(),
      key_bytes,
      key_bytes.length(),
      body,
      body.length(),
      body_extent,
    )
    if code == 0 {
      Ok(database_result_revision_ffi(self))
    } else {
      Err(operation_issue(self, code))
    }
  })
}

///|
/// Same original revision CAS, with one already-backed input extent. This
/// leaves the Database ceiling and every other caller's admission unchanged.
pub fn Database::compare_exchange_with_body_extent(
  self : Database,
  scope : String,
  key : String,
  revision : Int64,
  body : Bytes,
  body_extent : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  if body_extent < 0L || body_extent != body.length().to_int64() {
    return Err(InvalidLimit)
  }
  if revision < 0L {
    return Err(Collision)
  }
  self.with_original_store_sql(true, fn() {
    let scope_bytes = @utf8.encode(scope)
    let key_bytes = @utf8.encode(key)
    if !valid_name(scope_bytes) || !valid_name(key_bytes) {
      return Err(InvalidName)
    }
    let code = compare_exchange_body_extent_ffi(
      self,
      scope_bytes,
      scope_bytes.length(),
      key_bytes,
      key_bytes.length(),
      revision,
      body,
      body.length(),
      body_extent,
    )
    if code == 0 {
      Ok(database_result_revision_ffi(self))
    } else {
      Err(operation_issue(self, code))
    }
  })
}
