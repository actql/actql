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
  self.with_original_store_sql(false, () => {
    self.write_record(scope, key, body, @batch.InsertRecord, Some(body_extent))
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
  self.with_original_store_sql(true, () => {
    self.write_record(
      scope,
      key,
      body,
      @batch.ReplaceRecord(revision),
      Some(body_extent),
    )
  })
}
